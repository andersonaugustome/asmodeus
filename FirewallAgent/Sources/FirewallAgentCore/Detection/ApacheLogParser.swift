import Foundation

public struct ParsedAccess: Sendable, Hashable {
    public var ip: String
    public var timestamp: Date
    public var method: String
    public var target: String
    public var path: String
    public var query: String
    public var status: Int
    public var bytes: Int
    public var referer: String
    public var userAgent: String
    public var source: String
}

public struct ParsedErrorLog: Sendable, Hashable {
    public var timestamp: Date?
    public var level: String
    public var ip: String?
    public var path: String
    public var message: String
}

public enum ApacheLogParser {
    private static let accessPattern = try! NSRegularExpression(
        pattern: #"^(\S+) \S+ \S+ \[([^\]]+)\] "(\S+) ([^"]*) [^"]*" (\d{3}) (\S+)(?: "([^"]*)" "([^"]*)")?"#
    )

    private static let errorClientPattern = try! NSRegularExpression(
        pattern: #"\[client ([0-9a-fA-F\.:]+)(?::\d+)?\]"#
    )

    private static let errorLinePattern = try! NSRegularExpression(
        pattern: #"^\[([^\]]+)\] \[([^\]]+)\](?: \[pid [^\]]+\])?(?: \[client ([^\]]+)\])? ?(.*)$"#
    )

    private static let errorDateFormats = [
        "EEE MMM d HH:mm:ss.SSSSSS yyyy",
        "EEE MMM dd HH:mm:ss.SSSSSS yyyy",
        "EEE MMM d HH:mm:ss yyyy",
        "EEE MMM dd HH:mm:ss yyyy"
    ]

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd/MMM/yyyy:HH:mm:ss Z"
        return formatter
    }()
    private static let dateLock = NSLock()

    public static func parseAccessLine(_ line: String) -> ParsedAccess? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = accessPattern.firstMatch(in: line, range: range) else { return nil }
        guard let ip = capture(match, 1, in: line), IPAddress.isValid(stripPort(ip)),
              let dateText = capture(match, 2, in: line),
              let method = capture(match, 3, in: line),
              let target = capture(match, 4, in: line),
              let statusText = capture(match, 5, in: line),
              let status = Int(statusText) else { return nil }
        let bytesText = capture(match, 6, in: line) ?? "0"
        let referer = capture(match, 7, in: line) ?? ""
        let userAgent = capture(match, 8, in: line) ?? ""
        let decodedTarget = target.removingPercentEncoding ?? target
        let split = splitTarget(decodedTarget)
        return ParsedAccess(
            ip: stripPort(ip),
            timestamp: parseAccessDate(dateText) ?? Date(),
            method: method,
            target: String(decodedTarget.prefix(2048)),
            path: String(split.path.prefix(1024)),
            query: String(split.query.prefix(1024)),
            status: status,
            bytes: Int(bytesText) ?? 0,
            referer: referer == "-" ? "" : referer,
            userAgent: userAgent == "-" ? "" : userAgent,
            source: "access.log"
        )
    }

    public static func parseErrorLine(_ line: String) -> ParsedAccess? {
        let parsed = parseErrorLogLine(line)
        guard let ip = parsed.ip else { return nil }
        return ParsedAccess(
            ip: ip,
            timestamp: parsed.timestamp ?? Date(),
            method: "GET",
            target: parsed.path,
            path: parsed.path,
            query: "",
            status: 0,
            bytes: 0,
            referer: "",
            userAgent: "",
            source: "error.log"
        )
    }

    public static func parseErrorLogLine(_ line: String) -> ParsedErrorLog {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        if let match = errorLinePattern.firstMatch(in: line, range: range) {
            let timestamp = capture(match, 1, in: line).flatMap(parseErrorDate)
            let level = capture(match, 2, in: line) ?? ""
            let client = capture(match, 3, in: line).flatMap(normalizedClientIP)
            let message = capture(match, 4, in: line) ?? line
            return ParsedErrorLog(
                timestamp: timestamp,
                level: level,
                ip: client,
                path: extractErrorPath(message.isEmpty ? line : message),
                message: message.isEmpty ? line : message
            )
        }
        let fallbackIP: String?
        if let match = errorClientPattern.firstMatch(in: line, range: range),
           let raw = capture(match, 1, in: line) {
            fallbackIP = normalizedClientIP(raw)
        } else {
            fallbackIP = nil
        }
        return ParsedErrorLog(
            timestamp: nil,
            level: "",
            ip: fallbackIP,
            path: extractErrorPath(line),
            message: line
        )
    }

    private static func parseAccessDate(_ raw: String) -> Date? {
        dateLock.lock()
        defer { dateLock.unlock() }
        return dateFormatter.date(from: raw)
    }

    public static func parseErrorDate(_ raw: String) -> Date? {
        for format in errorDateFormats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                return date
            }
        }
        return nil
    }

    public static func splitTarget(_ target: String) -> (path: String, query: String) {
        if let index = target.firstIndex(of: "?") {
            let path = String(target[..<index])
            let query = String(target[target.index(after: index)...])
            return (path.isEmpty ? "/" : path, query)
        }
        return (target.isEmpty ? "/" : target, "")
    }

    private static func stripPort(_ value: String) -> String {
        if value.filter({ $0 == ":" }).count == 1, let colon = value.lastIndex(of: ":") {
            let host = String(value[..<colon])
            if IPAddress.family(of: host) == 2 /* AF_INET */ || host.contains(".") {
                return host
            }
        }
        return value
    }

    private static func normalizedClientIP(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("["), let end = value.firstIndex(of: "]") {
            value = String(value[value.index(after: value.startIndex)..<end])
        } else if value.filter({ $0 == ":" }).count == 1, let colon = value.lastIndex(of: ":") {
            let host = String(value[..<colon])
            if IPAddress.isValid(host) {
                value = host
            }
        }
        let stripped = stripPort(value)
        return IPAddress.isValid(stripped) ? stripped : (IPAddress.isValid(value) ? value : nil)
    }

    static func extractErrorPath(_ line: String) -> String {
        if let range = line.range(of: "File does not exist: ") {
            return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if let range = line.range(of: "client denied by server configuration: ") {
            return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if let range = line.range(of: "script '") {
            let rest = line[range.upperBound...]
            if let end = rest.firstIndex(of: "'") {
                return String(rest[..<end])
            }
        }
        return "/"
    }

    private static func capture(_ match: NSTextCheckingResult, _ index: Int, in line: String) -> String? {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: line) else { return nil }
        return String(line[swiftRange])
    }
}
