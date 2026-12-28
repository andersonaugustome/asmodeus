import Foundation
import SharedModels

public struct AgentConfiguration: Codable, Sendable {
    public var bindHost: String
    public var port: Int
    public var apiToken: String
    public var databasePath: String
    public var accessLogPath: String
    public var errorLogPath: String
    public var authLogPath: String?
    public var geoCityDatabasePath: String
    public var geoASNDatabasePath: String
    public var feedCheckoutPath: String
    public var bundledFeedPath: String
    public var operatingMode: OperatingMode
    public var nftTable: String
    public var serverLatitude: Double
    public var serverLongitude: Double
    public var serverLabel: String
    public var adminWhitelist: [String]
    public var feedRepositoryURL: String
    public var feedBranch: String
    public var feedSyncIntervalSeconds: Int
    public var eventRetention: Int
    public var defaultTempBanSeconds: Int

    public init(
        bindHost: String = "127.0.0.1",
        port: Int = 8787,
        apiToken: String,
        databasePath: String,
        accessLogPath: String,
        errorLogPath: String,
        authLogPath: String? = "/var/log/auth.log",
        geoCityDatabasePath: String,
        geoASNDatabasePath: String,
        feedCheckoutPath: String,
        bundledFeedPath: String,
        operatingMode: OperatingMode = .dryRun,
        nftTable: String = "ns_fw",
        serverLatitude: Double = -23.5505,
        serverLongitude: Double = -46.6333,
        serverLabel: String = "servidor",
        adminWhitelist: [String] = [],
        feedRepositoryURL: String = "",
        feedBranch: String = "main",
        feedSyncIntervalSeconds: Int = 60,
        eventRetention: Int = 50_000,
        defaultTempBanSeconds: Int = 900
    ) {
        self.bindHost = bindHost
        self.port = port
        self.apiToken = apiToken
        self.databasePath = databasePath
        self.accessLogPath = accessLogPath
        self.errorLogPath = errorLogPath
        self.authLogPath = authLogPath
        self.geoCityDatabasePath = geoCityDatabasePath
        self.geoASNDatabasePath = geoASNDatabasePath
        self.feedCheckoutPath = feedCheckoutPath
        self.bundledFeedPath = bundledFeedPath
        self.operatingMode = operatingMode
        self.nftTable = nftTable
        self.serverLatitude = serverLatitude
        self.serverLongitude = serverLongitude
        self.serverLabel = serverLabel
        self.adminWhitelist = adminWhitelist
        self.feedRepositoryURL = feedRepositoryURL
        self.feedBranch = feedBranch
        self.feedSyncIntervalSeconds = feedSyncIntervalSeconds
        self.eventRetention = eventRetention
        self.defaultTempBanSeconds = defaultTempBanSeconds
    }

    public static func load(from path: String) throws -> AgentConfiguration {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoder = JSONDecoder()
        return try decoder.decode(AgentConfiguration.self, from: data)
    }

    public func validated() throws -> AgentConfiguration {
        let allowedBinds: Set<String> = ["127.0.0.1", "::1"]
        guard allowedBinds.contains(bindHost) else {
            throw AgentError.publicBindForbidden(bindHost)
        }
        guard (1...65535).contains(port) else {
            throw AgentError.invalidConfiguration("Porta inválida")
        }
        guard apiToken.count >= 24 else {
            throw AgentError.invalidConfiguration("apiToken deve ter pelo menos 24 caracteres")
        }
        guard nftTable.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil else {
            throw AgentError.invalidConfiguration("Nome de tabela nftables inválido")
        }
        for cidr in adminWhitelist where IPAddress.normalizeCIDR(cidr) == nil {
            throw AgentError.invalidConfiguration("Whitelist administrativa inválida: \(cidr)")
        }
        return self
    }

    public var resolvedAuthLogPath: String {
        let path = authLogPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return path.isEmpty ? "/var/log/auth.log" : path
    }
}

public enum AgentError: Error, CustomStringConvertible, Sendable {
    case publicBindForbidden(String)
    case invalidConfiguration(String)
    case notFound(String)
    case rejected(String)
    case feed(String)

    public var description: String {
        switch self {
        case .publicBindForbidden(let host):
            return "Bind recusado em \(host). A API só pode escutar em 127.0.0.1 ou ::1."
        case .invalidConfiguration(let message), .notFound(let message), .rejected(let message), .feed(let message):
            return message
        }
    }
}
