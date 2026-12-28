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

public enum ApacheLogParser {
    private static let accessPattern = try! NSRegularExpression(
        pattern: #"^(\S+) \S+ \S+ \[([^\]]+)\] "(\S+) ([^"]*) [^"]*" (\d{3}) (\S+)(?: "([^"]*)" "([^"]*)")?"#
    )

    private static let errorClientPattern = try! NSRegularExpression(
        pattern: #"\[client ([0-9a-fA-F\.:]+)(?::\d+)?\]"#
    )

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd/MMM/yyyy:HH:mm:ss Z"
        return formatter
    }()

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
            timestamp: dateFormatter.date(from: dateText) ?? Date(),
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
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = errorClientPattern.firstMatch(in: line, range: range),
              let ip = capture(match, 1, in: line),
              IPAddress.isValid(ip) else { return nil }
        let path = extractErrorPath(line)
        return ParsedAccess(
            ip: ip,
            timestamp: Date(),
            method: "GET",
            target: path,
            path: path,
            query: "",
            status: 0,
            bytes: 0,
            referer: "",
            userAgent: "",
            source: "error.log"
        )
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

    private static func extractErrorPath(_ line: String) -> String {
        if let range = line.range(of: "File does not exist: ") {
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
