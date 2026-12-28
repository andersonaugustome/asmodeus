import Foundation

public enum Severity: String, Codable, Sendable, CaseIterable, Comparable {
    case info
    case low
    case medium
    case high
    case critical

    private var rank: Int {
        switch self {
        case .info: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        case .critical: 4
        }
    }

    public static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum EnforcementAction: String, Codable, Sendable, CaseIterable {
    case log
    case dryRun = "dry_run"
    case tempBan = "temp_ban"
    case permBan = "perm_ban"

    public var blocksTraffic: Bool {
        self == .tempBan || self == .permBan
    }
}

public enum OperatingMode: String, Codable, Sendable, CaseIterable {
    case dryRun = "dry_run"
    case active
}

public enum RuleCategory: String, Codable, Sendable, CaseIterable {
    case rateLimit = "rate_limit"
    case sensitivePath = "sensitive_path"
    case bruteForce = "brute_force"
    case maliciousUserAgent = "malicious_user_agent"
    case sqlInjection = "sql_injection"
    case xss
    case pathTraversal = "path_traversal"
    case commandInjection = "command_injection"
    case httpStatusBurst = "http_status_burst"
    case laravelRoute = "laravel_route"
}

public enum MatchType: String, Codable, Sendable, CaseIterable {
    case exact
    case prefix
    case contains
    case regex
}

public enum MatchTarget: String, Codable, Sendable, CaseIterable {
    case path
    case query
    case requestTarget = "request_target"
    case userAgent = "user_agent"
    case method
}

public enum EventKind: String, Codable, Sendable, CaseIterable {
    case access
    case suspicious
    case attack
    case blocked
}

public enum BanKind: String, Codable, Sendable, CaseIterable {
    case temporary
    case permanent
}

public enum SignatureSource: String, Codable, Sendable {
    case feed
    case local
    case override
}

public enum FeedSyncState: String, Codable, Sendable {
    case idle
    case running
    case succeeded
    case failed
}

public enum AgentHealth: String, Codable, Sendable {
    case starting
    case online
    case degraded
    case offline
}

public struct GeoPoint: Codable, Sendable, Hashable {
    public var latitude: Double
    public var longitude: Double
    public var countryCode: String?
    public var countryName: String?
    public var city: String?
    public var asn: Int?
    public var asnOrganization: String?

    public init(
        latitude: Double,
        longitude: Double,
        countryCode: String? = nil,
        countryName: String? = nil,
        city: String? = nil,
        asn: Int? = nil,
        asnOrganization: String? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.countryCode = countryCode
        self.countryName = countryName
        self.city = city
        self.asn = asn
        self.asnOrganization = asnOrganization
    }
}

public struct ServerLocation: Codable, Sendable, Hashable {
    public var label: String
    public var latitude: Double
    public var longitude: Double

    public init(label: String, latitude: Double, longitude: Double) {
        self.label = label
        self.latitude = latitude
        self.longitude = longitude
    }
}
