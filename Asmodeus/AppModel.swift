import Combine
import Foundation
import SharedModels

@MainActor
final class AppModel: ObservableObject {
    @Published var servers: [ServerProfile] = []
    @Published var selectedServerID: UUID?
    @Published var sidebar: SidebarItem = .dashboard
    @Published var tunnelState: TunnelState = .disconnected
    @Published var status: ServerStatus?
    @Published var events: [AccessEvent] = []
    @Published var bans: [BanRecord] = []
    @Published var whitelist: [WhitelistEntry] = []
    @Published var allowedCountries: [CountryAllow] = []
    @Published var rules: [DetectionRule] = []
    @Published var signatures: [Signature] = []
    @Published var metrics: MetricsResponse = MetricsResponse(points: [], categories: [])
    @Published var globeFilter: GlobeFilter = .all
    @Published var selectedEvent: AccessEvent?
    @Published var lastError: String?
    @Published var autoRotate = true
    @Published var signatureQuery = ""
    @Published var testTarget = "/.env"
    @Published var testUserAgent = "Mozilla/5.0"
    @Published var testResult: SignatureTestResponse?
    @Published var feedURL = ""
    @Published var feedBranch = "main"

    let tunnel = SSHTunnelController()

    private var streamTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var recentBlocks: [Date] = []

    var selectedServer: ServerProfile? {
        servers.first(where: { $0.id == selectedServerID })
    }

    var filteredEvents: [AccessEvent] {
        let cutoff = Date().addingTimeInterval(-3_600)
        return events.filter { event in
            guard event.timestamp >= cutoff else { return false }
            switch globeFilter {
            case .all: return true
            case .attacks: return event.kind != .access
            case .blocked: return event.kind == .blocked
            }
        }
    }

    init() {
        loadServers()
        tunnel.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.tunnelState = state
                if state == .connected {
                    self?.startSession()
                }
            }
            .store(in: &cancellables)
        NotificationService.requestAuthorization()
    }

    func loadServers() {
        let url = Self.storeURL()
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) else { return }
        servers = decoded
        selectedServerID = decoded.first?.id
    }

    func saveServer(_ profile: ServerProfile, apiToken: String, keyPassphrase: String, sshPassword: String) {
        let updating = servers.contains(where: { $0.id == profile.id })
        if let index = servers.firstIndex(where: { $0.id == profile.id }) {
            servers[index] = profile
        } else {
            servers.append(profile)
        }
        selectedServerID = profile.id
        persistServers()

        let tokenAccount = "token.\(profile.id.uuidString)"
        if !apiToken.isEmpty {
            try? KeychainStore.set(apiToken, account: tokenAccount)
        }

        switch profile.authMethod {
        case .key:
            KeychainStore.delete(account: "ssh.\(profile.id.uuidString)")
            if !keyPassphrase.isEmpty {
                try? KeychainStore.set(keyPassphrase, account: "pass.\(profile.id.uuidString)")
            } else if !updating {
                KeychainStore.delete(account: "pass.\(profile.id.uuidString)")
            }
        case .password:
            KeychainStore.delete(account: "pass.\(profile.id.uuidString)")
            if !sshPassword.isEmpty {
                try? KeychainStore.set(sshPassword, account: "ssh.\(profile.id.uuidString)")
            }
        }

        if updating, tunnel.localPort != nil || tunnelState != .disconnected {
            disconnect()
        }
    }

    func storedSecretExists(account: String) -> Bool {
        guard let value = KeychainStore.get(account: account) else { return false }
        return !value.isEmpty
    }

    func deleteServer(_ profile: ServerProfile) {
        servers.removeAll { $0.id == profile.id }
        KeychainStore.delete(account: "token.\(profile.id.uuidString)")
        KeychainStore.delete(account: "pass.\(profile.id.uuidString)")
        KeychainStore.delete(account: "ssh.\(profile.id.uuidString)")
        if selectedServerID == profile.id {
            selectedServerID = servers.first?.id
        }
        persistServers()
    }

    func connectSelected() {
        guard let server = selectedServer else {
            lastError = "Cadastre um servidor antes de conectar."
            return
        }
        guard let token = KeychainStore.get(account: "token.\(server.id.uuidString)"), !token.isEmpty else {
            lastError = "Token da API ausente no Keychain."
            return
        }
        lastError = nil
        switch server.authMethod {
        case .key:
            guard !server.privateKeyPath.isEmpty else {
                lastError = "Escolha a chave privada SSH deste servidor."
                return
            }
            let passphrase = KeychainStore.get(account: "pass.\(server.id.uuidString)")
            tunnel.connect(profile: server, secret: passphrase)
        case .password:
            guard let password = KeychainStore.get(account: "ssh.\(server.id.uuidString)"), !password.isEmpty else {
                lastError = "Senha SSH ausente no Keychain."
                return
            }
            tunnel.connect(profile: server, secret: password)
        }
        _ = token
    }

    func disconnect() {
        streamTask?.cancel()
        pollTask?.cancel()
        tunnel.disconnect()
        status = nil
    }

    func ban(ip: String, permanent: Bool, reason: String = "Ação manual no painel") async {
        guard let client = client() else { return }
        do {
            _ = try await client.ban(BanRequest(ip: ip, kind: permanent ? .permanent : .temporary, seconds: 900, reason: reason))
            bans = try await client.bans()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadApacheLogs(source: ApacheLogSource, query: String, status: Int?) async -> (ApacheLogPage, ApacheLogStats)? {
        guard let client = client() else { return nil }
        do {
            async let page = client.apacheLogs(source: source, query: query, status: status)
            async let stats = client.apacheLogStats()
            let loaded = (try await page, try await stats)
            lastError = nil
            return loaded
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func unban(_ ban: BanRecord) async {
        guard let client = client() else { return }
        do {
            try await client.unban(id: ban.id)
            bans = try await client.bans()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addWhitelist(cidr: String, note: String) async {
        guard let client = client() else { return }
        do {
            _ = try await client.addWhitelist(WhitelistRequest(cidr: cidr, note: note))
            whitelist = try await client.whitelist()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func removeWhitelist(_ entry: WhitelistEntry) async {
        guard let client = client() else { return }
        do {
            try await client.removeWhitelist(id: entry.id)
            whitelist = try await client.whitelist()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addAllowedCountry(countryCode: String, note: String) async -> Bool {
        guard let client = client() else { return false }
        do {
            _ = try await client.addAllowedCountry(CountryAllowRequest(countryCode: countryCode, note: note))
            allowedCountries = try await client.allowedCountries()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func removeAllowedCountry(_ entry: CountryAllow) async {
        guard let client = client() else { return }
        do {
            try await client.removeAllowedCountry(id: entry.id)
            allowedCountries = try await client.allowedCountries()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveRule(_ rule: DetectionRule) async {
        guard let client = client() else { return }
        do {
            let updated = try await client.updateRule(rule)
            if let index = rules.firstIndex(where: { $0.id == updated.id }) {
                rules[index] = updated
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveSettings(_ settings: AgentSettings) async {
        guard let client = client() else { return }
        do {
            _ = try await client.updateSettings(settings)
            status = try await client.status()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func runSignatureTest() async {
        guard let client = client() else { return }
        do {
            testResult = try await client.testSignature(SignatureTestRequest(target: testTarget, userAgent: testUserAgent))
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveFeedConfiguration() async {
        guard let client = client() else { return }
        do {
            _ = try await client.updateFeed(FeedUpdateRequest(repositoryURL: feedURL, branch: feedBranch))
            status = try await client.status()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func syncFeed() async {
        guard let client = client() else { return }
        do {
            _ = try await client.syncFeed()
            signatures = try await client.signatures()
            status = try await client.status()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func toggleSignature(_ signature: Signature) async {
        guard let client = client() else { return }
        do {
            try await client.overrideSignature(SignatureOverride(id: signature.id, enabled: !signature.enabled))
            signatures = try await client.signatures()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func startSession() {
        streamTask?.cancel()
        pollTask?.cancel()
        pollTask = Task { await pollDashboard() }
        streamTask = Task { await listen() }
    }

    private func pollDashboard() async {
        await refreshAll()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            await refreshAll()
        }
    }

    private func refreshAll() async {
        guard let client = client() else { return }
        do {
            async let status = client.status()
            async let events = client.events()
            async let bans = client.bans()
            async let whitelist = client.whitelist()
            async let allowedCountries = client.allowedCountries()
            async let rules = client.rules()
            async let signatures = client.signatures()
            async let metrics = client.metrics()
            self.status = try await status
            self.events = try await events
            self.bans = try await bans
            self.whitelist = try await whitelist
            self.allowedCountries = try await allowedCountries
            self.rules = try await rules
            self.signatures = try await signatures
            self.metrics = try await metrics
            feedURL = self.status?.feed.repositoryURL ?? feedURL
            feedBranch = self.status?.feed.branch ?? feedBranch
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func listen() async {
        guard let client = client() else { return }
        let socket = client.stream()
        socket.resume()
        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let payload): data = payload
                @unknown default: continue
                }
                let decoded = try APIJSON.decoder().decode(StreamMessage.self, from: data)
                apply(decoded)
            } catch {
                break
            }
        }
        socket.cancel(with: .goingAway, reason: nil)
    }

    private func apply(_ message: StreamMessage) {
        if let status = message.status { self.status = status }
        if let event = message.event {
            events.insert(event, at: 0)
            if events.count > 500 { events.removeLast(events.count - 500) }
            if event.kind == .blocked {
                recentBlocks.append(Date())
                recentBlocks.removeAll { $0 < Date().addingTimeInterval(-60) }
                let threshold = status?.settings.notifyBlockedSpike ?? 20
                if recentBlocks.count == threshold {
                    NotificationService.notify(title: "Pico de bloqueios", body: "\(threshold) bloqueios no último minuto em \(selectedServer?.name ?? "servidor").")
                }
            }
        }
        if message.type == .ban || message.type == .unban {
            Task { await refreshBans() }
        }
    }

    private func refreshBans() async {
        guard let client = client() else { return }
        bans = (try? await client.bans()) ?? bans
    }

    private func client() -> AgentAPIClient? {
        guard let port = tunnel.localPort,
              let server = selectedServer,
              let token = KeychainStore.get(account: "token.\(server.id.uuidString)") else { return nil }
        return AgentAPIClient(baseURL: URL(string: "http://127.0.0.1:\(port)")!, token: token)
    }

    private func persistServers() {
        let url = Self.storeURL()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(servers) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func storeURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Asmodeus/servers.json")
    }
}
