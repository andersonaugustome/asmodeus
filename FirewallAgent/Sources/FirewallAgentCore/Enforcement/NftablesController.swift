import Foundation
import SharedModels

struct EnforcementSnapshot: Sendable {
    var backend: String
    var available: Bool
    var detail: String
}

actor NftablesController {
    private let table: String
    private var simulatedTemp: [String: Date] = [:]
    private var simulatedPerm: Set<String> = []
    private var simulatedWhite: Set<String> = []
    private(set) var snapshot: EnforcementSnapshot

    init(table: String) {
        self.table = table
        #if os(Linux)
        self.snapshot = EnforcementSnapshot(backend: "nftables", available: false, detail: "nftables ainda não inicializado")
        #else
        self.snapshot = EnforcementSnapshot(backend: "simulation", available: true, detail: "Backend de simulação fora do Linux")
        #endif
    }

    func bootstrap(whitelist: [WhitelistEntry], bans: [BanRecord]) async {
        #if os(Linux)
        do {
            try await ensureLayout()
            try await replaceSets(whitelist: whitelist, bans: bans)
            snapshot = EnforcementSnapshot(backend: "nftables", available: true, detail: "Tabela inet \(table) ativa")
        } catch {
            snapshot = EnforcementSnapshot(backend: "nftables", available: false, detail: String(describing: error))
        }
        #else
        simulatedWhite = Set(whitelist.map(\.cidr))
        for ban in bans where ban.active {
            if ban.kind == .permanent {
                simulatedPerm.insert(ban.ip)
            } else if let expires = ban.expiresAt {
                simulatedTemp[ban.ip] = expires
            }
        }
        snapshot = EnforcementSnapshot(backend: "simulation", available: true, detail: "Simulação local; nenhum pacote é descartado")
        #endif
    }

    func syncWhitelist(_ entries: [WhitelistEntry]) async throws {
        #if os(Linux)
        try await nft(["flush", "set", "inet", table, "whitelist4"])
        try await nft(["flush", "set", "inet", table, "whitelist6"])
        for entry in entries {
            try await addWhitelist(entry.cidr)
        }
        #else
        simulatedWhite = Set(entries.map(\.cidr))
        #endif
    }

    func applyBan(_ ban: BanRecord) async throws {
        guard IPAddress.isValid(ban.ip) else {
            throw AgentError.rejected("IP inválido para banimento")
        }
        #if os(Linux)
        let family = IPAddress.family(of: ban.ip) == AF_INET ? "4" : "6"
        if ban.kind == .permanent {
            try await nft(["add", "element", "inet", table, "permban\(family)", "{ \(ban.ip) }"])
        } else {
            let seconds = max(1, Int((ban.expiresAt ?? Date().addingTimeInterval(900)).timeIntervalSinceNow))
            try await nft(["add", "element", "inet", table, "tempban\(family)", "{ \(ban.ip) timeout \(seconds)s }"])
        }
        #else
        if ban.kind == .permanent {
            simulatedPerm.insert(ban.ip)
        } else {
            simulatedTemp[ban.ip] = ban.expiresAt ?? Date().addingTimeInterval(900)
        }
        #endif
    }

    func removeBan(ip: String) async throws {
        guard IPAddress.isValid(ip) else { return }
        #if os(Linux)
        let family = IPAddress.family(of: ip) == AF_INET ? "4" : "6"
        _ = try? await nft(["delete", "element", "inet", table, "tempban\(family)", "{ \(ip) }"])
        _ = try? await nft(["delete", "element", "inet", table, "permban\(family)", "{ \(ip) }"])
        #else
        simulatedTemp.removeValue(forKey: ip)
        simulatedPerm.remove(ip)
        #endif
    }

    #if os(Linux)
    private func ensureLayout() async throws {
        let script = """
        table inet \(table) {
            set whitelist4 { type ipv4_addr; flags interval; }
            set whitelist6 { type ipv6_addr; flags interval; }
            set tempban4 { type ipv4_addr; flags timeout; }
            set tempban6 { type ipv6_addr; flags timeout; }
            set permban4 { type ipv4_addr; flags interval; }
            set permban6 { type ipv6_addr; flags interval; }
            chain input {
                type filter hook input priority -10; policy accept;
                iif "lo" accept
                ct state established,related accept
                ip saddr @whitelist4 accept
                ip6 saddr @whitelist6 accept
                ip saddr @tempban4 drop
                ip6 saddr @tempban6 drop
                ip saddr @permban4 drop
                ip6 saddr @permban6 drop
            }
        }
        """
        _ = try? await nft(["delete", "table", "inet", table])
        try await nft(script: script)
    }

    private func replaceSets(whitelist: [WhitelistEntry], bans: [BanRecord]) async throws {
        for entry in whitelist {
            try await addWhitelist(entry.cidr)
        }
        for ban in bans where ban.active {
            if let expires = ban.expiresAt, expires <= Date() { continue }
            try await applyBan(ban)
        }
    }

    private func addWhitelist(_ cidr: String) async throws {
        guard let normalized = IPAddress.normalizeCIDR(cidr) else {
            throw AgentError.rejected("CIDR inválido: \(cidr)")
        }
        let address = normalized.split(separator: "/").first.map(String.init) ?? normalized
        let family = IPAddress.family(of: address) == AF_INET ? "4" : "6"
        try await nft(["add", "element", "inet", table, "whitelist\(family)", "{ \(normalized) }"])
    }

    private func nft(_ arguments: [String]) async throws {
        guard let binary = Platform.which(["/usr/sbin/nft", "/sbin/nft", "/usr/bin/nft"]) else {
            throw AgentError.rejected("Binário nft não encontrado")
        }
        let result = try await ProcessRunner.run(executable: binary, arguments: arguments, timeout: 8)
        if result.status != 0 {
            throw AgentError.rejected(result.stderr.isEmpty ? result.stdout : result.stderr)
        }
    }

    private func nft(script: String) async throws {
        guard let binary = Platform.which(["/usr/sbin/nft", "/sbin/nft", "/usr/bin/nft"]) else {
            throw AgentError.rejected("Binário nft não encontrado")
        }
        let result = try await ProcessRunner.run(
            executable: binary,
            arguments: ["-f", "-"],
            stdin: Data(script.utf8),
            timeout: 8
        )
        if result.status != 0 {
            throw AgentError.rejected(result.stderr.isEmpty ? result.stdout : result.stderr)
        }
    }
    #endif
}

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
