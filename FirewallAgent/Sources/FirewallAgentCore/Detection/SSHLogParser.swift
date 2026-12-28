import Foundation

public enum SSHLogParser {
    private static let failurePattern = try! NSRegularExpression(
        pattern: #"sshd(?:-session)?\[\d+\]: (?:Failed (?:password|publickey|keyboard-interactive(?:/pam)?) for (?:invalid user )?\S+ from |error: maximum authentication attempts exceeded for (?:invalid user )?\S+ from )([0-9a-fA-F\.:]+) port \d+"#
    )

    public static func parseFailure(_ line: String) -> ParsedAccess? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = failurePattern.firstMatch(in: line, range: range),
              let ip = capture(match, 1, in: line),
              IPAddress.isValid(ip) else { return nil }
        return ParsedAccess(
            ip: ip,
            timestamp: Date(),
            method: "SSH",
            target: "/ssh",
            path: "/ssh",
            query: "",
            status: 401,
            bytes: 0,
            referer: "",
            userAgent: "",
            source: "auth.log"
        )
    }

    private static func capture(_ match: NSTextCheckingResult, _ index: Int, in line: String) -> String? {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: line) else { return nil }
        return String(line[swiftRange])
    }
}
