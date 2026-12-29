import Foundation

public enum ApacheLogSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case access
    case error

    public var id: String { rawValue }

    public var fileLabel: String {
        switch self {
        case .access: "access.log"
        case .error: "error.log"
        }
    }
}

public struct ApacheLogEntry: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var source: ApacheLogSource
    public var raw: String
    public var timestamp: Date?
    public var ip: String?
    public var method: String?
    public var path: String
    public var query: String
    public var status: Int?
    public var bytes: Int?
    public var userAgent: String
    public var level: String?
    public var message: String

    public init(
        id: String,
        source: ApacheLogSource,
        raw: String,
        timestamp: Date? = nil,
        ip: String? = nil,
        method: String? = nil,
        path: String = "",
        query: String = "",
        status: Int? = nil,
        bytes: Int? = nil,
        userAgent: String = "",
        level: String? = nil,
        message: String = ""
    ) {
        self.id = id
        self.source = source
        self.raw = raw
        self.timestamp = timestamp
        self.ip = ip
        self.method = method
        self.path = path
        self.query = query
        self.status = status
        self.bytes = bytes
        self.userAgent = userAgent
        self.level = level
        self.message = message
    }
}

public struct ApacheLogPage: Codable, Sendable {
    public var source: ApacheLogSource
    public var path: String
    public var entries: [ApacheLogEntry]
    public var scannedLines: Int
    public var truncated: Bool
    public var hasMore: Bool
    public var fileExists: Bool
    public var readable: Bool
    public var detail: String

    public init(
        source: ApacheLogSource,
        path: String,
        entries: [ApacheLogEntry],
        scannedLines: Int,
        truncated: Bool,
        hasMore: Bool,
        fileExists: Bool,
        readable: Bool,
        detail: String = ""
    ) {
        self.source = source
        self.path = path
        self.entries = entries
        self.scannedLines = scannedLines
        self.truncated = truncated
        self.hasMore = hasMore
        self.fileExists = fileExists
        self.readable = readable
        self.detail = detail
    }

    public static func unavailable(source: ApacheLogSource, path: String, detail: String, exists: Bool) -> ApacheLogPage {
        ApacheLogPage(
            source: source,
            path: path,
            entries: [],
            scannedLines: 0,
            truncated: false,
            hasMore: false,
            fileExists: exists,
            readable: false,
            detail: detail
        )
    }
}

public struct LogPathCount: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(status):\(path)" }
    public var path: String
    public var status: Int
    public var count: Int

    public init(path: String, status: Int, count: Int) {
        self.path = path
        self.status = status
        self.count = count
    }
}

public struct LogIPCount: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(status):\(ip)" }
    public var ip: String
    public var status: Int
    public var count: Int

    public init(ip: String, status: Int, count: Int) {
        self.ip = ip
        self.status = status
        self.count = count
    }
}

public struct ApacheLogStats: Codable, Sendable {
    public var path: String
    public var rangeSeconds: Int
    public var total: Int
    public var status404: Int
    public var status403: Int
    public var top404Paths: [LogPathCount]
    public var top403Paths: [LogPathCount]
    public var top404IPs: [LogIPCount]
    public var top403IPs: [LogIPCount]
    public var scannedLines: Int
    public var truncated: Bool
    public var fileExists: Bool
    public var readable: Bool
    public var detail: String

    public init(
        path: String,
        rangeSeconds: Int,
        total: Int,
        status404: Int,
        status403: Int,
        top404Paths: [LogPathCount],
        top403Paths: [LogPathCount],
        top404IPs: [LogIPCount],
        top403IPs: [LogIPCount],
        scannedLines: Int,
        truncated: Bool,
        fileExists: Bool,
        readable: Bool,
        detail: String = ""
    ) {
        self.path = path
        self.rangeSeconds = rangeSeconds
        self.total = total
        self.status404 = status404
        self.status403 = status403
        self.top404Paths = top404Paths
        self.top403Paths = top403Paths
        self.top404IPs = top404IPs
        self.top403IPs = top403IPs
        self.scannedLines = scannedLines
        self.truncated = truncated
        self.fileExists = fileExists
        self.readable = readable
        self.detail = detail
    }

    public static func unavailable(path: String, rangeSeconds: Int, detail: String, exists: Bool) -> ApacheLogStats {
        ApacheLogStats(
            path: path,
            rangeSeconds: rangeSeconds,
            total: 0,
            status404: 0,
            status403: 0,
            top404Paths: [],
            top403Paths: [],
            top404IPs: [],
            top403IPs: [],
            scannedLines: 0,
            truncated: false,
            fileExists: exists,
            readable: false,
            detail: detail
        )
    }
}
