import Foundation
import SharedModels

enum ApacheLogReader {
    static let maxScanBytes = 16 * 1024 * 1024
    static let maxLineLength = 8_192
    static let defaultLimit = 250
    static let maxLimit = 500
    static let topLimit = 8

    static func page(
        source: ApacheLogSource,
        path: String,
        query: String,
        status: Int?,
        limit: Int
    ) -> ApacheLogPage {
        let snapshot = load(path: path)
        guard snapshot.readable else {
            return .unavailable(source: source, path: path, detail: snapshot.detail, exists: snapshot.exists)
        }

        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cappedLimit = min(max(limit, 1), maxLimit)
        var matches: [ApacheLogEntry] = []
        var scanned = 0
        var hasMore = false

        for (index, line) in snapshot.lines.reversed().enumerated() {
            scanned += 1
            let entry = parse(line: line, source: source, index: index)
            guard matchesFilter(entry, query: needle, status: status) else { continue }
            if matches.count < cappedLimit {
                matches.append(entry)
            } else {
                hasMore = true
                break
            }
        }

        return ApacheLogPage(
            source: source,
            path: path,
            entries: matches,
            scannedLines: scanned,
            truncated: snapshot.truncated,
            hasMore: hasMore,
            fileExists: true,
            readable: true,
            detail: snapshot.detail
        )
    }

    static func stats(path: String, rangeSeconds: Int) -> ApacheLogStats {
        let snapshot = load(path: path)
        guard snapshot.readable else {
            return .unavailable(path: path, rangeSeconds: rangeSeconds, detail: snapshot.detail, exists: snapshot.exists)
        }

        let cutoff = Date().addingTimeInterval(TimeInterval(-rangeSeconds))
        var total = 0
        var status404 = 0
        var status403 = 0
        var paths404: [String: Int] = [:]
        var paths403: [String: Int] = [:]
        var ips404: [String: Int] = [:]
        var ips403: [String: Int] = [:]
        var scanned = 0

        for line in snapshot.lines {
            scanned += 1
            guard let parsed = ApacheLogParser.parseAccessLine(line) else { continue }
            if parsed.timestamp < cutoff { continue }
            total += 1
            switch parsed.status {
            case 404:
                status404 += 1
                paths404[parsed.path, default: 0] += 1
                ips404[parsed.ip, default: 0] += 1
            case 403:
                status403 += 1
                paths403[parsed.path, default: 0] += 1
                ips403[parsed.ip, default: 0] += 1
            default:
                break
            }
        }

        return ApacheLogStats(
            path: path,
            rangeSeconds: rangeSeconds,
            total: total,
            status404: status404,
            status403: status403,
            top404Paths: topPaths(paths404, status: 404),
            top403Paths: topPaths(paths403, status: 403),
            top404IPs: topIPs(ips404, status: 404),
            top403IPs: topIPs(ips403, status: 403),
            scannedLines: scanned,
            truncated: snapshot.truncated,
            fileExists: true,
            readable: true,
            detail: snapshot.detail
        )
    }

    static func parse(line: String, source: ApacheLogSource, index: Int) -> ApacheLogEntry {
        let clipped = String(line.prefix(maxLineLength))
        switch source {
        case .access:
            if let parsed = ApacheLogParser.parseAccessLine(clipped) {
                return ApacheLogEntry(
                    id: "access-\(index)",
                    source: .access,
                    raw: clipped,
                    timestamp: parsed.timestamp,
                    ip: parsed.ip,
                    method: parsed.method,
                    path: parsed.path,
                    query: parsed.query,
                    status: parsed.status,
                    bytes: parsed.bytes,
                    userAgent: parsed.userAgent,
                    message: parsed.path
                )
            }
            return ApacheLogEntry(
                id: "access-\(index)",
                source: .access,
                raw: clipped,
                message: clipped
            )
        case .error:
            let parsed = ApacheLogParser.parseErrorLogLine(clipped)
            return ApacheLogEntry(
                id: "error-\(index)",
                source: .error,
                raw: clipped,
                timestamp: parsed.timestamp,
                ip: parsed.ip,
                path: parsed.path,
                level: parsed.level.isEmpty ? nil : parsed.level,
                message: parsed.message
            )
        }
    }

    private static func matchesFilter(_ entry: ApacheLogEntry, query: String, status: Int?) -> Bool {
        if let status {
            if let entryStatus = entry.status {
                if entryStatus != status { return false }
            } else if !matchesErrorStatus(entry, status: status) {
                return false
            }
        }
        guard !query.isEmpty else { return true }
        let haystacks = [
            entry.raw,
            entry.ip ?? "",
            entry.path,
            entry.query,
            entry.userAgent,
            entry.message,
            entry.level ?? "",
            entry.method ?? "",
            entry.status.map(String.init) ?? ""
        ]
        return haystacks.contains { $0.lowercased().contains(query) }
    }

    private static func matchesErrorStatus(_ entry: ApacheLogEntry, status: Int) -> Bool {
        let text = (entry.raw + " " + entry.message).lowercased()
        switch status {
        case 404:
            return text.contains("404") || text.contains("file does not exist") || text.contains("not found")
        case 403:
            return text.contains("403") || text.contains("denied") || text.contains("forbidden")
        default:
            return text.contains(String(status))
        }
    }

    private static func topPaths(_ counts: [String: Int], status: Int) -> [LogPathCount] {
        counts
            .map { LogPathCount(path: $0.key, status: status, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs.path < rhs.path }
                return lhs.count > rhs.count
            }
            .prefix(topLimit)
            .map { $0 }
    }

    private static func topIPs(_ counts: [String: Int], status: Int) -> [LogIPCount] {
        counts
            .map { LogIPCount(ip: $0.key, status: status, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs.ip < rhs.ip }
                return lhs.count > rhs.count
            }
            .prefix(topLimit)
            .map { $0 }
    }

    private struct Snapshot {
        var lines: [String]
        var truncated: Bool
        var exists: Bool
        var readable: Bool
        var detail: String
    }

    private static func load(path: String) -> Snapshot {
        guard FileManager.default.fileExists(atPath: path) else {
            return Snapshot(lines: [], truncated: false, exists: false, readable: false, detail: "Arquivo não encontrado: \(path)")
        }
        do {
            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            let start = size > UInt64(maxScanBytes) ? size - UInt64(maxScanBytes) : 0
            try handle.seek(toOffset: start)
            var data = Data()
            while true {
                let chunk = try handle.read(upToCount: 64 * 1024) ?? Data()
                if chunk.isEmpty { break }
                data.append(chunk)
                if data.count > maxScanBytes + 64 * 1024 { break }
            }
            var text = String(decoding: data, as: UTF8.self)
            if start > 0, let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map { line -> String in
                var value = String(line)
                if value.hasSuffix("\r") { value.removeLast() }
                return String(value.prefix(maxLineLength))
            }
            return Snapshot(
                lines: lines,
                truncated: start > 0,
                exists: true,
                readable: true,
                detail: start > 0 ? "Leitura limitada aos últimos \(maxScanBytes / (1024 * 1024)) MB do arquivo." : ""
            )
        } catch {
            return Snapshot(
                lines: [],
                truncated: false,
                exists: true,
                readable: false,
                detail: "Sem permissão para ler \(path)"
            )
        }
    }
}
