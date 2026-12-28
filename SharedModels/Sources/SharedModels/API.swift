import Foundation

public struct HealthResponse: Codable, Sendable {
    public var ok: Bool
    public var service: String
    public var bind: String

    public init(ok: Bool, service: String, bind: String) {
        self.ok = ok
        self.service = service
        self.bind = bind
    }
}

public struct CountryCount: Codable, Sendable, Hashable, Identifiable {
    public var id: String { countryCode }
    public var countryCode: String
    public var countryName: String
    public var count: Int

    public init(countryCode: String, countryName: String, count: Int) {
        self.countryCode = countryCode
        self.countryName = countryName
        self.count = count
    }
}

public struct ServerStatus: Codable, Sendable {
    public var health: AgentHealth
    public var hostname: String
    public var operatingMode: OperatingMode
    public var enforcementBackend: String
    public var startedAt: Date
    public var uptimeSeconds: Int
    public var requestsToday: Int
    public var blockedToday: Int
    public var alertsToday: Int
    public var activeBans: Int
    public var whitelistCount: Int
    public var topAttackCountries: [CountryCount]
    public var feed: FeedConfiguration
    public var geoDatabaseLoaded: Bool
    public var accessLogPath: String
    public var lastEventAt: Date?
    public var serverLocation: ServerLocation
    public var degradedReasons: [String]
    public var settings: AgentSettings
    public var resources: HostResources?

    public init(
        health: AgentHealth,
        hostname: String,
        operatingMode: OperatingMode,
        enforcementBackend: String,
        startedAt: Date,
        uptimeSeconds: Int,
        requestsToday: Int,
        blockedToday: Int,
        alertsToday: Int,
        activeBans: Int,
        whitelistCount: Int,
        topAttackCountries: [CountryCount],
        feed: FeedConfiguration,
        geoDatabaseLoaded: Bool,
        accessLogPath: String,
        lastEventAt: Date?,
        serverLocation: ServerLocation,
        degradedReasons: [String],
        settings: AgentSettings,
        resources: HostResources? = nil
    ) {
        self.health = health
        self.hostname = hostname
        self.operatingMode = operatingMode
        self.enforcementBackend = enforcementBackend
        self.startedAt = startedAt
        self.uptimeSeconds = uptimeSeconds
        self.requestsToday = requestsToday
        self.blockedToday = blockedToday
        self.alertsToday = alertsToday
        self.activeBans = activeBans
        self.whitelistCount = whitelistCount
        self.topAttackCountries = topAttackCountries
        self.feed = feed
        self.geoDatabaseLoaded = geoDatabaseLoaded
        self.accessLogPath = accessLogPath
        self.lastEventAt = lastEventAt
        self.serverLocation = serverLocation
        self.degradedReasons = degradedReasons
        self.settings = settings
        self.resources = resources
    }
}

public struct HostResources: Codable, Sendable, Hashable {
    public var cpuPercent: Double
    public var memoryUsedBytes: UInt64
    public var memoryTotalBytes: UInt64
    public var memoryPercent: Double

    public init(cpuPercent: Double, memoryUsedBytes: UInt64, memoryTotalBytes: UInt64, memoryPercent: Double) {
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.memoryPercent = memoryPercent
    }
}

public struct MetricPoint: Codable, Sendable, Hashable, Identifiable {
    public var id: Int { minute }
    public var minute: Int
    public var requests: Int
    public var blocked: Int
    public var alerts: Int

    public init(minute: Int, requests: Int, blocked: Int, alerts: Int) {
        self.minute = minute
        self.requests = requests
        self.blocked = blocked
        self.alerts = alerts
    }

    public var date: Date {
        Date(timeIntervalSince1970: TimeInterval(minute * 60))
    }
}

public struct CategoryMetric: Codable, Sendable, Hashable, Identifiable {
    public var id: String { category.rawValue }
    public var category: RuleCategory
    public var count: Int

    public init(category: RuleCategory, count: Int) {
        self.category = category
        self.count = count
    }
}

public struct MetricsResponse: Codable, Sendable {
    public var points: [MetricPoint]
    public var categories: [CategoryMetric]

    public init(points: [MetricPoint], categories: [CategoryMetric]) {
        self.points = points
        self.categories = categories
    }
}

public struct EventPage: Codable, Sendable {
    public var events: [AccessEvent]
    public var nextCursor: String?

    public init(events: [AccessEvent], nextCursor: String? = nil) {
        self.events = events
        self.nextCursor = nextCursor
    }
}

public struct BanRequest: Codable, Sendable {
    public var ip: String
    public var kind: BanKind
    public var seconds: Int?
    public var reason: String

    public init(ip: String, kind: BanKind, seconds: Int? = nil, reason: String) {
        self.ip = ip
        self.kind = kind
        self.seconds = seconds
        self.reason = reason
    }
}

public struct CountryAllow: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var countryCode: String
    public var note: String
    public var createdAt: Date

    public init(id: String = UUID().uuidString, countryCode: String, note: String, createdAt: Date = Date()) {
        self.id = id
        self.countryCode = countryCode
        self.note = note
        self.createdAt = createdAt
    }
}

public struct CountryAllowRequest: Codable, Sendable {
    public var countryCode: String
    public var note: String

    public init(countryCode: String, note: String) {
        self.countryCode = countryCode
        self.note = note
    }
}

public struct WhitelistRequest: Codable, Sendable {
    public var cidr: String
    public var note: String

    public init(cidr: String, note: String) {
        self.cidr = cidr
        self.note = note
    }
}

public struct SignatureTestRequest: Codable, Sendable {
    public var method: String
    public var target: String
    public var userAgent: String
    public var status: Int

    public init(method: String = "GET", target: String, userAgent: String = "", status: Int = 200) {
        self.method = method
        self.target = target
        self.userAgent = userAgent
        self.status = status
    }
}

public struct SignatureMatchResult: Codable, Sendable, Identifiable, Hashable {
    public var id: String { signatureID }
    public var signatureID: String
    public var category: RuleCategory
    public var severity: Severity
    public var suggestedAction: EnforcementAction
    public var description: String

    public init(
        signatureID: String,
        category: RuleCategory,
        severity: Severity,
        suggestedAction: EnforcementAction,
        description: String
    ) {
        self.signatureID = signatureID
        self.category = category
        self.severity = severity
        self.suggestedAction = suggestedAction
        self.description = description
    }
}

public struct SignatureTestResponse: Codable, Sendable {
    public var matches: [SignatureMatchResult]
    public var normalizedTarget: String

    public init(matches: [SignatureMatchResult], normalizedTarget: String) {
        self.matches = matches
        self.normalizedTarget = normalizedTarget
    }
}

public struct FeedUpdateRequest: Codable, Sendable {
    public var repositoryURL: String
    public var branch: String
    public var authMode: String
    public var sshKeyPath: String?
    public var token: String?

    public init(
        repositoryURL: String,
        branch: String,
        authMode: String = "none",
        sshKeyPath: String? = nil,
        token: String? = nil
    ) {
        self.repositoryURL = repositoryURL
        self.branch = branch
        self.authMode = authMode
        self.sshKeyPath = sshKeyPath
        self.token = token
    }
}

public struct APIErrorBody: Codable, Sendable {
    public var error: String

    public init(error: String) {
        self.error = error
    }
}

public enum StreamMessageType: String, Codable, Sendable {
    case hello
    case status
    case event
    case ban
    case unban
    case feed
}

public struct StreamMessage: Codable, Sendable {
    public var type: StreamMessageType
    public var event: AccessEvent?
    public var status: ServerStatus?
    public var ban: BanRecord?
    public var ip: String?
    public var feed: FeedConfiguration?

    public init(
        type: StreamMessageType,
        event: AccessEvent? = nil,
        status: ServerStatus? = nil,
        ban: BanRecord? = nil,
        ip: String? = nil,
        feed: FeedConfiguration? = nil
    ) {
        self.type = type
        self.event = event
        self.status = status
        self.ban = ban
        self.ip = ip
        self.feed = feed
    }
}

public struct FeedManifest: Codable, Sendable {
    public var schemaVersion: Int
    public var feedVersion: String
    public var generatedAt: String
    public var files: [String]

    public init(schemaVersion: Int, feedVersion: String, generatedAt: String, files: [String]) {
        self.schemaVersion = schemaVersion
        self.feedVersion = feedVersion
        self.generatedAt = generatedAt
        self.files = files
    }
}

public struct SignatureFile: Codable, Sendable {
    public var schemaVersion: Int
    public var category: RuleCategory
    public var signatures: [Signature]

    public init(schemaVersion: Int, category: RuleCategory, signatures: [Signature]) {
        self.schemaVersion = schemaVersion
        self.category = category
        self.signatures = signatures
    }
}

public enum APIJSON {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = parseISO8601(raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Data ISO-8601 inválida: \(raw)")
        }
        return decoder
    }

    private static func parseISO8601(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}
