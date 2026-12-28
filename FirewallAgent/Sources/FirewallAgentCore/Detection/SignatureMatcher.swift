import Foundation
import SharedModels

public enum SignatureMatcher {
    public static func validate(_ signature: Signature) throws {
        guard !signature.id.isEmpty, signature.id.count <= 80 else {
            throw AgentError.feed("Assinatura com id inválido")
        }
        guard !signature.pattern.isEmpty, signature.pattern.count <= 256 else {
            throw AgentError.feed("Padrão inválido em \(signature.id)")
        }
        guard !signature.targets.isEmpty else {
            throw AgentError.feed("Assinatura \(signature.id) sem alvo de comparação")
        }
        if signature.matchType == .regex {
            try validateRegex(signature.pattern, id: signature.id)
            _ = try NSRegularExpression(pattern: signature.pattern, options: signature.caseSensitive ? [] : [.caseInsensitive])
        }
    }

    public static func matches(_ signature: Signature, access: ParsedAccess) -> Bool {
        guard signature.enabled else { return false }
        for target in signature.targets {
            let haystack = value(for: target, access: access)
            if match(pattern: signature.pattern, type: signature.matchType, haystack: haystack, caseSensitive: signature.caseSensitive) {
                return true
            }
        }
        return false
    }

    public static func match(pattern: String, type: MatchType, haystack: String, caseSensitive: Bool) -> Bool {
        let left = caseSensitive ? haystack : haystack.lowercased()
        let right = caseSensitive ? pattern : pattern.lowercased()
        switch type {
        case .exact:
            return left == right
        case .prefix:
            return left.hasPrefix(right)
        case .contains:
            return left.contains(right)
        case .regex:
            let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
            let range = NSRange(left.startIndex..<left.endIndex, in: left)
            return regex.firstMatch(in: left, range: range) != nil
        }
    }

    private static func value(for target: MatchTarget, access: ParsedAccess) -> String {
        switch target {
        case .path: access.path
        case .query: access.query
        case .requestTarget: access.target
        case .userAgent: access.userAgent
        case .method: access.method
        }
    }

    private static func validateRegex(_ pattern: String, id: String) throws {
        let dangerous = ["(.+)+", "(.*)*", "(.+)*", "(.*)+", "([a-z]+)+", "(a+)+"]
        let lowered = pattern.lowercased()
        if dangerous.contains(where: { lowered.contains($0) }) {
            throw AgentError.feed("Regex potencialmente catastrófica em \(id)")
        }
        var depth = 0
        for character in pattern {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            if depth > 8 {
                throw AgentError.feed("Regex com aninhamento excessivo em \(id)")
            }
        }
    }
}

public enum SignatureMerge {
    public static func effective(
        feed: [Signature],
        local: [Signature],
        overrides: [SignatureOverride]
    ) -> [Signature] {
        let overrideMap = Dictionary(uniqueKeysWithValues: overrides.map { ($0.id, $0) })
        var merged: [Signature] = feed.map { signature in
            apply(overrideMap[signature.id], to: signature)
        }
        let feedIDs = Set(feed.map(\.id))
        for signature in local where !feedIDs.contains(signature.id) {
            var custom = signature
            custom.source = .local
            merged.append(apply(overrideMap[signature.id], to: custom))
        }
        return merged
    }

    private static func apply(_ override: SignatureOverride?, to signature: Signature) -> Signature {
        guard let override else { return signature }
        var updated = signature
        if let enabled = override.enabled { updated.enabled = enabled }
        if let action = override.suggestedAction { updated.suggestedAction = action }
        if let severity = override.severity { updated.severity = severity }
        if let pattern = override.pattern { updated.pattern = pattern }
        if let matchType = override.matchType { updated.matchType = matchType }
        if let description = override.description { updated.description = description }
        if signature.source == .feed {
            updated.source = .override
        }
        return updated
    }
}
