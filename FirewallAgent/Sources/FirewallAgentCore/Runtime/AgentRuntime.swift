import Foundation
import SharedModels

actor AgentRuntime {
    let configuration: AgentConfiguration
    let startedAt = Date()
    private let database: AgentDatabase
    private let geo: GeoIPService
    private let nft: NftablesController
    private let limiter = RateLimiter()
    private let engine = DetectionEngine()
    private let feedSync: GitFeedSynchronizer
    private let hub: EventHub
    private var snapshot: RuleSnapshot
    private var feed: FeedConfiguration
    private var lastEventAt: Date?
    private var feedToken: String?
    private let hostMonitor = HostMonitor()

    init(configuration: AgentConfiguration, database: AgentDatabase, hub: EventHub) {
        self.configuration = configuration
        self.database = database
        self.hub = hub
        self.geo = GeoIPService()
        self.nft = NftablesController(table: configuration.nftTable)
        self.feedSync = GitFeedSynchronizer(checkoutPath: configuration.feedCheckoutPath)
        self.snapshot = RuleSnapshot(rules: [], signatures: [], whitelist: [], allowedCountries: [], settings: AgentSettings())
        self.feed = FeedConfiguration(
            repositoryURL: configuration.feedRepositoryURL,
            branch: configuration.feedBranch
        )
    }

    func bootstrap() async throws {
        await geo.load(cityPath: configuration.geoCityDatabasePath, asnPath: configuration.geoASNDatabasePath)

        let existingRuleIDs = Set((try await database.rules()).map(\.id))
        for rule in DefaultCatalog.rules(tempBanSeconds: configuration.defaultTempBanSeconds) where !existingRuleIDs.contains(rule.id) {
            try await database.saveRule(rule)
        }
        for entry in DefaultCatalog.systemWhitelist() {
            if try await database.whitelist().contains(where: { $0.cidr == entry.cidr }) == false {
                try await database.saveWhitelist(entry)
            }
        }
        for cidr in configuration.adminWhitelist {
            guard let normalized = IPAddress.normalizeCIDR(cidr) else { continue }
            if try await database.whitelist().contains(where: { $0.cidr == normalized }) == false {
                try await database.saveWhitelist(WhitelistEntry(cidr: normalized, note: "Administrador"))
            }
        }

        if try await database.feedSignatures().isEmpty {
            if FileManager.default.fileExists(atPath: configuration.bundledFeedPath + "/manifest.json") {
                let loaded = try FeedLoader.load(from: configuration.bundledFeedPath)
                try await database.replaceFeedSignatures(loaded.signatures)
                feed.feedVersion = loaded.manifest.feedVersion
                feed.lastCommit = "bundled"
                feed.lastSyncAt = Date()
                feed.state = .succeeded
            }
        }

        if let stored = try await database.loadCodable(AgentSettings.self, key: "settings") {
            snapshot.settings = stored
        } else {
            snapshot.settings = AgentSettings(
                operatingMode: configuration.operatingMode,
                defaultTempBanSeconds: configuration.defaultTempBanSeconds,
                eventRetention: configuration.eventRetention,
                feedSyncIntervalSeconds: configuration.feedSyncIntervalSeconds
            )
            try await database.saveCodable(snapshot.settings, key: "settings")
        }
        if let storedFeed = try await database.loadCodable(FeedConfiguration.self, key: "feed") {
            feed = storedFeed
        }
        feedToken = try await database.string(for: "feedToken")

        _ = try await database.deactivateExpiredBans()
        try await reloadSnapshot()
        let bans = try await database.bans(activeOnly: true)
        await nft.bootstrap(whitelist: snapshot.whitelist, bans: bans)
        if snapshot.settings.operatingMode == .active {
            try ensureActiveModeAllowed()
        }
    }

    func status() async -> ServerStatus {
        let counts = (try? await database.todayCounts()) ?? (0, 0, 0)
        let bans = (try? await database.bans(activeOnly: true)) ?? []
        let countries = (try? await database.topAttackCountries(limit: 5)) ?? []
        let enforcement = await nft.snapshot
        let geoLoaded = await geo.cityLoaded
        var reasons: [String] = []
        if !enforcement.available { reasons.append(enforcement.detail) }
        if !geoLoaded { reasons.append("Base GeoLite2 City não carregada") }
        if snapshot.settings.operatingMode == .dryRun { reasons.append("Modo dry-run: bloqueios não são aplicados no kernel") }
        let health: AgentHealth = enforcement.available || enforcement.backend == "simulation" ? (reasons.isEmpty ? .online : .degraded) : .degraded
        return ServerStatus(
            health: health,
            hostname: Platform.hostname,
            operatingMode: snapshot.settings.operatingMode,
            enforcementBackend: enforcement.backend,
            startedAt: startedAt,
            uptimeSeconds: Int(Date().timeIntervalSince(startedAt)),
            requestsToday: counts.0,
            blockedToday: counts.1,
            alertsToday: counts.2,
            activeBans: bans.count,
            whitelistCount: snapshot.whitelist.count,
            topAttackCountries: countries,
            feed: sanitizedFeed(),
            geoDatabaseLoaded: geoLoaded,
            accessLogPath: configuration.accessLogPath,
            lastEventAt: lastEventAt,
            serverLocation: ServerLocation(
                label: configuration.serverLabel,
                latitude: configuration.serverLatitude,
                longitude: configuration.serverLongitude
            ),
            degradedReasons: reasons,
            settings: snapshot.settings,
            resources: hostMonitor.sample()
        )
    }

    func handle(line: String, source: String) async {
        let parsed: ParsedAccess?
        if source == "auth.log" {
            parsed = SSHLogParser.parseFailure(line)
        } else if source == "error.log" {
            parsed = ApacheLogParser.parseErrorLine(line)
        } else {
            parsed = ApacheLogParser.parseAccessLine(line)
        }
        guard let parsed else { return }
        if source == "error.log" {
            let interesting = snapshot.signatures.contains { SignatureMatcher.matches($0, access: parsed) }
            guard interesting else { return }
        }
        await ingest(parsed)
    }

    func ingest(_ access: ParsedAccess) async {
        let geoPoint = await geo.resolve(access.ip)
        let decision = await engine.evaluate(access: access, snapshot: snapshot, limiter: limiter, countryCode: geoPoint?.countryCode)
        var applied = false
        if decision.action.blocksTraffic && snapshot.settings.operatingMode == .active {
            do {
                _ = try await ban(
                    BanRequest(
                        ip: access.ip,
                        kind: decision.action == .permBan ? .permanent : .temporary,
                        seconds: decision.banSeconds ?? snapshot.settings.defaultTempBanSeconds,
                        reason: decision.reason
                    ),
                    sourceRuleID: decision.ruleID,
                    automatic: true
                )
                applied = true
            } catch {
                applied = false
            }
        }
        let kind: EventKind
        if applied {
            kind = .blocked
        } else {
            kind = decision.kind
        }
        let event = AccessEvent(
            timestamp: access.timestamp,
            kind: kind,
            ip: access.ip,
            method: access.method,
            path: access.path,
            query: access.query,
            status: access.status,
            userAgent: access.userAgent,
            bytes: access.bytes,
            ruleID: decision.ruleID,
            signatureID: decision.signatureID,
            category: decision.category,
            severity: decision.severity,
            action: decision.action,
            applied: applied,
            reason: decision.reason,
            geo: geoPoint,
            source: access.source
        )
        try? await database.insertEvent(event, retention: snapshot.settings.eventRetention)
        try? await database.bumpMetrics(at: event.timestamp, kind: event.kind, category: event.category)
        lastEventAt = event.timestamp
        await hub.publish(StreamMessage(type: .event, event: event))
    }

    func events(since: Date?, kind: EventKind?, limit: Int) async throws -> [AccessEvent] {
        try await database.events(since: since, kind: kind, limit: min(max(limit, 1), 1_000))
    }

    func metrics(rangeSeconds: Int) async throws -> MetricsResponse {
        let since = Int(Date().addingTimeInterval(TimeInterval(-rangeSeconds)).timeIntervalSince1970) / 60
        return try await database.metrics(sinceMinute: since)
    }

    func listBans() async throws -> [BanRecord] {
        _ = try await database.deactivateExpiredBans()
        return try await database.bans(activeOnly: true)
    }

    @discardableResult
    func ban(_ request: BanRequest, sourceRuleID: String? = nil, automatic: Bool = false) async throws -> BanRecord {
        guard IPAddress.isValid(request.ip) else { throw AgentError.rejected("IP inválido") }
        if isWhitelisted(request.ip) {
            throw AgentError.rejected("IP protegido pela whitelist")
        }
        let expires: Date?
        if request.kind == .temporary {
            let seconds = request.seconds ?? snapshot.settings.defaultTempBanSeconds
            expires = Date().addingTimeInterval(TimeInterval(max(30, seconds)))
        } else {
            expires = nil
        }
        let record = BanRecord(
            ip: request.ip,
            kind: request.kind,
            reason: request.reason,
            expiresAt: expires,
            sourceRuleID: sourceRuleID
        )
        try await database.saveBan(record)
        if snapshot.settings.operatingMode == .active {
            try await nft.applyBan(record)
        }
        await hub.publish(StreamMessage(type: .ban, ban: record))
        _ = automatic
        return record
    }

    func unban(id: String) async throws {
        guard let ban = try await database.deactivateBan(id: id) else {
            throw AgentError.notFound("Banimento não encontrado")
        }
        try await nft.removeBan(ip: ban.ip)
        await hub.publish(StreamMessage(type: .unban, ip: ban.ip))
    }

    func listWhitelist() -> [WhitelistEntry] {
        snapshot.whitelist
    }

    func addWhitelist(_ request: WhitelistRequest) async throws -> WhitelistEntry {
        guard let cidr = IPAddress.normalizeCIDR(request.cidr) else {
            throw AgentError.rejected("CIDR inválido")
        }
        let entry = WhitelistEntry(cidr: cidr, note: request.note)
        try await database.saveWhitelist(entry)
        try await reloadSnapshot()
        try await nft.syncWhitelist(snapshot.whitelist)
        if let existing = try await database.bans(activeOnly: true).first(where: { IPAddress.contains(cidr: cidr, ip: $0.ip) }) {
            try await unban(id: existing.id)
        }
        return entry
    }

    func removeWhitelist(id: String) async throws {
        _ = try await database.deleteWhitelist(id: id)
        try await reloadSnapshot()
        try await nft.syncWhitelist(snapshot.whitelist)
    }

    func listAllowedCountries() -> [CountryAllow] {
        snapshot.allowedCountries
    }

    func addAllowedCountry(_ request: CountryAllowRequest) async throws -> CountryAllow {
        let code = request.countryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 2, code.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
            throw AgentError.rejected("Informe o país com duas letras, por exemplo BR")
        }
        if let existing = snapshot.allowedCountries.first(where: { $0.countryCode == code }) {
            return existing
        }
        let entry = CountryAllow(countryCode: code, note: request.note.trimmingCharacters(in: .whitespacesAndNewlines))
        try await database.saveAllowedCountry(entry)
        try await reloadSnapshot()
        return entry
    }

    func removeAllowedCountry(id: String) async throws {
        guard try await database.deleteAllowedCountry(id: id) != nil else {
            throw AgentError.notFound("País permitido não encontrado")
        }
        try await reloadSnapshot()
    }

    func listRules() -> [DetectionRule] { snapshot.rules }

    func updateRule(_ rule: DetectionRule) async throws -> DetectionRule {
        var updated = rule
        updated.updatedAt = Date()
        try await database.saveRule(updated)
        try await reloadSnapshot()
        return updated
    }

    func updateSettings(_ settings: AgentSettings) async throws -> AgentSettings {
        if settings.operatingMode == .active {
            try ensureActiveModeAllowed()
            let enforcement = await nft.snapshot
            if enforcement.backend == "nftables" && !enforcement.available {
                throw AgentError.rejected("nftables indisponível; modo ativo recusado")
            }
        }
        snapshot.settings = settings
        try await database.saveCodable(settings, key: "settings")
        if settings.operatingMode == .active {
            let bans = try await database.bans(activeOnly: true)
            await nft.bootstrap(whitelist: snapshot.whitelist, bans: bans)
        }
        return settings
    }

    func listSignatures() -> [Signature] { snapshot.signatures }

    func saveLocalSignature(_ signature: Signature) async throws -> Signature {
        var stored = signature
        stored.source = .local
        try SignatureMatcher.validate(stored)
        try await database.saveLocalSignature(stored)
        try await reloadSnapshot()
        return stored
    }

    func deleteLocalSignature(id: String) async throws {
        try await database.deleteLocalSignature(id: id)
        try await reloadSnapshot()
    }

    func saveOverride(_ override: SignatureOverride) async throws {
        try await database.saveOverride(override)
        try await reloadSnapshot()
    }

    func testSignature(_ request: SignatureTestRequest) -> SignatureTestResponse {
        let split = ApacheLogParser.splitTarget(request.target.removingPercentEncoding ?? request.target)
        let access = ParsedAccess(
            ip: "127.0.0.1",
            timestamp: Date(),
            method: request.method,
            target: request.target,
            path: split.path,
            query: split.query,
            status: request.status,
            bytes: 0,
            referer: "",
            userAgent: request.userAgent,
            source: "test"
        )
        return SignatureTestResponse(
            matches: engine.test(access: access, signatures: snapshot.signatures),
            normalizedTarget: request.target
        )
    }

    func feedConfiguration() -> FeedConfiguration { sanitizedFeed() }

    func updateFeed(_ request: FeedUpdateRequest) async throws -> FeedConfiguration {
        feed.repositoryURL = request.repositoryURL
        feed.branch = request.branch
        feed.authMode = request.authMode
        feed.sshKeyPath = request.sshKeyPath
        if let token = request.token, !token.isEmpty {
            feedToken = token
            try await database.setString(token, for: "feedToken")
        }
        try await database.saveCodable(feed, key: "feed")
        return sanitizedFeed()
    }

    func synchronizeFeed() async throws -> FeedConfiguration {
        feed.state = .running
        feed.lastError = nil
        await hub.publish(StreamMessage(type: .feed, feed: sanitizedFeed()))
        do {
            let result = try await feedSync.synchronize(configuration: feed, token: feedToken)
            try await database.replaceFeedSignatures(result.signatures)
            feed.lastCommit = result.commit
            feed.feedVersion = result.manifest.feedVersion
            feed.lastSyncAt = Date()
            feed.state = .succeeded
            feed.lastError = nil
            try await database.saveCodable(feed, key: "feed")
            try await reloadSnapshot()
        } catch {
            feed.state = .failed
            feed.lastError = String(describing: error)
            try? await database.saveCodable(feed, key: "feed")
            await hub.publish(StreamMessage(type: .feed, feed: sanitizedFeed()))
            throw error
        }
        await hub.publish(StreamMessage(type: .feed, feed: sanitizedFeed()))
        return sanitizedFeed()
    }

    func expireBans() async {
        guard let expired = try? await database.deactivateExpiredBans() else { return }
        for ban in expired {
            try? await nft.removeBan(ip: ban.ip)
            await hub.publish(StreamMessage(type: .unban, ip: ban.ip))
        }
    }

    func currentDatabase() -> AgentDatabase { database }

    private func reloadSnapshot() async throws {
        snapshot.rules = try await database.rules()
        let feedSignatures = try await database.feedSignatures()
        let local = try await database.localSignatures()
        let overrides = try await database.overrides()
        snapshot.signatures = SignatureMerge.effective(feed: feedSignatures, local: local, overrides: overrides)
        snapshot.whitelist = try await database.whitelist()
        snapshot.allowedCountries = try await database.allowedCountries()
    }

    private func isWhitelisted(_ ip: String) -> Bool {
        snapshot.whitelist.contains { IPAddress.contains(cidr: $0.cidr, ip: ip) }
    }

    private func ensureActiveModeAllowed() throws {
        let adminEntries = snapshot.whitelist.filter { !$0.system }
        guard !adminEntries.isEmpty else {
            throw AgentError.rejected("Modo ativo exige ao menos um IP administrativo na whitelist")
        }
    }

    private func sanitizedFeed() -> FeedConfiguration {
        var copy = feed
        copy.sshKeyPath = feed.sshKeyPath
        return copy
    }
}
