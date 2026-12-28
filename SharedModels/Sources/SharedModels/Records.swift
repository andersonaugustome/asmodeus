import Foundation

public struct AccessEvent: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var timestamp: Date
    public var kind: EventKind
    public var ip: String
    public var method: String
    public var path: String
    public var query: String
    public var status: Int
    public var userAgent: String
    public var bytes: Int
    public var ruleID: String?
    public var signatureID: String?
    public var category: RuleCategory?
    public var severity: Severity
    public var action: EnforcementAction
    public var applied: Bool
    public var reason: String
    public var geo: GeoPoint?
    public var source: String

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        kind: EventKind,
        ip: String,
        method: String,
        path: String,
        query: String = "",
        status: Int,
        userAgent: String = "",
        bytes: Int = 0,
        ruleID: String? = nil,
        signatureID: String? = nil,
        category: RuleCategory? = nil,
        severity: Severity = .info,
        action: EnforcementAction = .log,
        applied: Bool = false,
        reason: String = "",
        geo: GeoPoint? = nil,
        source: String = "access.log"
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.ip = ip
        self.method = method
        self.path = path
        self.query = query
        self.status = status
        self.userAgent = userAgent
        self.bytes = bytes
        self.ruleID = ruleID
        self.signatureID = signatureID
        self.category = category
        self.severity = severity
        self.action = action
        self.applied = applied
        self.reason = reason
        self.geo = geo
        self.source = source
    }
}

public struct BanRecord: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var ip: String
    public var kind: BanKind
    public var reason: String
    public var createdAt: Date
    public var expiresAt: Date?
    public var sourceRuleID: String?
    public var active: Bool

    public init(
        id: String = UUID().uuidString,
        ip: String,
        kind: BanKind,
        reason: String,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        sourceRuleID: String? = nil,
        active: Bool = true
    ) {
        self.id = id
        self.ip = ip
        self.kind = kind
        self.reason = reason
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.sourceRuleID = sourceRuleID
        self.active = active
    }

    public var remainingSeconds: Int? {
        guard let expiresAt else { return nil }
        return max(0, Int(expiresAt.timeIntervalSinceNow.rounded()))
    }
}

public struct WhitelistEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var cidr: String
    public var note: String
    public var createdAt: Date
    public var system: Bool

    public init(
        id: String = UUID().uuidString,
        cidr: String,
        note: String,
        createdAt: Date = Date(),
        system: Bool = false
    ) {
        self.id = id
        self.cidr = cidr
        self.note = note
        self.createdAt = createdAt
        self.system = system
    }
}

public struct RuleLimits: Codable, Sendable, Hashable {
    public var requestsPerSecond: Int?
    public var requestsPerMinute: Int?
    public var windowSeconds: Int?
    public var statusCodes: [Int]?
    public var statusThreshold: Int?
    public var banSeconds: Int?
    public var routes: [String]?

    public init(
        requestsPerSecond: Int? = nil,
        requestsPerMinute: Int? = nil,
        windowSeconds: Int? = nil,
        statusCodes: [Int]? = nil,
        statusThreshold: Int? = nil,
        banSeconds: Int? = nil,
        routes: [String]? = nil
    ) {
        self.requestsPerSecond = requestsPerSecond
        self.requestsPerMinute = requestsPerMinute
        self.windowSeconds = windowSeconds
        self.statusCodes = statusCodes
        self.statusThreshold = statusThreshold
        self.banSeconds = banSeconds
        self.routes = routes
    }
}

public struct RuleExceptions: Codable, Sendable, Hashable {
    public var paths: [String]
    public var cidrs: [String]
    public var userAgents: [String]

    public init(paths: [String] = [], cidrs: [String] = [], userAgents: [String] = []) {
        self.paths = paths
        self.cidrs = cidrs
        self.userAgents = userAgents
    }
}

public struct DetectionRule: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var category: RuleCategory
    public var enabled: Bool
    public var severity: Severity
    public var action: EnforcementAction
    public var useSignatureAction: Bool
    public var priority: Int
    public var limits: RuleLimits
    public var exceptions: RuleExceptions
    public var updatedAt: Date

    public init(
        id: String,
        name: String,
        category: RuleCategory,
        enabled: Bool = true,
        severity: Severity,
        action: EnforcementAction,
        useSignatureAction: Bool = true,
        priority: Int = 100,
        limits: RuleLimits = RuleLimits(),
        exceptions: RuleExceptions = RuleExceptions(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.enabled = enabled
        self.severity = severity
        self.action = action
        self.useSignatureAction = useSignatureAction
        self.priority = priority
        self.limits = limits
        self.exceptions = exceptions
        self.updatedAt = updatedAt
    }
}

public struct Signature: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var category: RuleCategory
    public var pattern: String
    public var matchType: MatchType
    public var targets: [MatchTarget]
    public var severity: Severity
    public var suggestedAction: EnforcementAction
    public var description: String
    public var enabled: Bool
    public var source: SignatureSource
    public var caseSensitive: Bool

    public init(
        id: String,
        category: RuleCategory,
        pattern: String,
        matchType: MatchType,
        targets: [MatchTarget],
        severity: Severity,
        suggestedAction: EnforcementAction,
        description: String,
        enabled: Bool = true,
        source: SignatureSource = .feed,
        caseSensitive: Bool = false
    ) {
        self.id = id
        self.category = category
        self.pattern = pattern
        self.matchType = matchType
        self.targets = targets
        self.severity = severity
        self.suggestedAction = suggestedAction
        self.description = description
        self.enabled = enabled
        self.source = source
        self.caseSensitive = caseSensitive
    }
}

public struct SignatureOverride: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var enabled: Bool?
    public var suggestedAction: EnforcementAction?
    public var severity: Severity?
    public var pattern: String?
    public var matchType: MatchType?
    public var description: String?

    public init(
        id: String,
        enabled: Bool? = nil,
        suggestedAction: EnforcementAction? = nil,
        severity: Severity? = nil,
        pattern: String? = nil,
        matchType: MatchType? = nil,
        description: String? = nil
    ) {
        self.id = id
        self.enabled = enabled
        self.suggestedAction = suggestedAction
        self.severity = severity
        self.pattern = pattern
        self.matchType = matchType
        self.description = description
    }
}

public struct AgentSettings: Codable, Sendable, Hashable {
    public var operatingMode: OperatingMode
    public var defaultTempBanSeconds: Int
    public var eventRetention: Int
    public var feedSyncIntervalSeconds: Int
    public var notifyBlockedSpike: Int

    public init(
        operatingMode: OperatingMode = .dryRun,
        defaultTempBanSeconds: Int = 900,
        eventRetention: Int = 50_000,
        feedSyncIntervalSeconds: Int = 3_600,
        notifyBlockedSpike: Int = 20
    ) {
        self.operatingMode = operatingMode
        self.defaultTempBanSeconds = defaultTempBanSeconds
        self.eventRetention = eventRetention
        self.feedSyncIntervalSeconds = feedSyncIntervalSeconds
        self.notifyBlockedSpike = notifyBlockedSpike
    }
}

public struct FeedConfiguration: Codable, Sendable, Hashable {
    public var repositoryURL: String
    public var branch: String
    public var authMode: String
    public var sshKeyPath: String?
    public var lastCommit: String?
    public var lastSyncAt: Date?
    public var lastError: String?
    public var state: FeedSyncState
    public var feedVersion: String?

    public init(
        repositoryURL: String = "",
        branch: String = "main",
        authMode: String = "none",
        sshKeyPath: String? = nil,
        lastCommit: String? = nil,
        lastSyncAt: Date? = nil,
        lastError: String? = nil,
        state: FeedSyncState = .idle,
        feedVersion: String? = nil
    ) {
        self.repositoryURL = repositoryURL
        self.branch = branch
        self.authMode = authMode
        self.sshKeyPath = sshKeyPath
        self.lastCommit = lastCommit
        self.lastSyncAt = lastSyncAt
        self.lastError = lastError
        self.state = state
        self.feedVersion = feedVersion
    }
}
