import Foundation
import SharedModels

struct DetectionDecision: Sendable {
    var kind: EventKind
    var severity: Severity
    var action: EnforcementAction
    var ruleID: String?
    var signatureID: String?
    var category: RuleCategory?
    var reason: String
    var banSeconds: Int?
}

struct RuleSnapshot: Sendable {
    var rules: [DetectionRule]
    var signatures: [Signature]
    var whitelist: [WhitelistEntry]
    var allowedCountries: [CountryAllow]
    var settings: AgentSettings
}

struct DetectionEngine: Sendable {
    func evaluate(
        access: ParsedAccess,
        snapshot: RuleSnapshot,
        limiter: RateLimiter,
        countryCode: String? = nil
    ) async -> DetectionDecision {
        if snapshot.whitelist.contains(where: { IPAddress.contains(cidr: $0.cidr, ip: access.ip) }) {
            return DetectionDecision(
                kind: .access,
                severity: .info,
                action: .log,
                ruleID: nil,
                signatureID: nil,
                category: nil,
                reason: "IP em whitelist",
                banSeconds: nil
            )
        }

        if !snapshot.allowedCountries.isEmpty {
            let code = countryCode?.uppercased()
            let permitted = code.flatMap { value in
                snapshot.allowedCountries.first(where: { $0.countryCode == value })
            }
            if permitted == nil {
                let label = code ?? "desconhecido"
                return applyMode(
                    DetectionDecision(
                        kind: .attack,
                        severity: .high,
                        action: .tempBan,
                        ruleID: "country.\(label)",
                        signatureID: nil,
                        category: nil,
                        reason: "País fora da lista permitida: \(label)",
                        banSeconds: snapshot.settings.defaultTempBanSeconds
                    ),
                    settings: snapshot.settings
                )
            }
        }

        let sshAttempt = access.source == "auth.log"
        if !sshAttempt {
            await limiter.recordHit(key: "ip:\(access.ip)")
            await limiter.recordHit(key: "iproute:\(access.ip):\(access.path)")
        }

        var best: DetectionDecision?

        for rule in snapshot.rules where rule.enabled {
            if sshAttempt && rule.id != "brute.ssh" { continue }
            if !sshAttempt && rule.id == "brute.ssh" { continue }
            if isExcepted(rule, access: access) { continue }
            if let decision = await evaluate(rule: rule, access: access, snapshot: snapshot, limiter: limiter) {
                best = stronger(best, decision)
            }
        }

        if let best {
            return applyMode(best, settings: snapshot.settings)
        }
        return DetectionDecision(
            kind: .access,
            severity: .info,
            action: .log,
            ruleID: nil,
            signatureID: nil,
            category: nil,
            reason: "Acesso analisado",
            banSeconds: nil
        )
    }

    func test(access: ParsedAccess, signatures: [Signature]) -> [SignatureMatchResult] {
        signatures.compactMap { signature in
            guard SignatureMatcher.matches(signature, access: access) else { return nil }
            return SignatureMatchResult(
                signatureID: signature.id,
                category: signature.category,
                severity: signature.severity,
                suggestedAction: signature.suggestedAction,
                description: signature.description
            )
        }
    }

    private func evaluate(
        rule: DetectionRule,
        access: ParsedAccess,
        snapshot: RuleSnapshot,
        limiter: RateLimiter
    ) async -> DetectionDecision? {
        switch rule.category {
        case .rateLimit:
            let perSecond = rule.limits.requestsPerSecond ?? Int.max
            let perMinute = rule.limits.requestsPerMinute ?? Int.max
            let secondCount = await limiter.count(key: "ip:\(access.ip)", window: 1)
            let minuteWindow = TimeInterval(rule.limits.windowSeconds ?? 60)
            let minuteCount = await limiter.count(key: "ip:\(access.ip)", window: minuteWindow)
            guard secondCount > perSecond || minuteCount > perMinute else { return nil }
            return decision(rule: rule, signature: nil, reason: "Rate limit excedido (\(secondCount)/s, \(minuteCount)/janela)")
        case .bruteForce:
            guard routeMatches(access.path, prefixes: rule.limits.routes ?? []) else { return nil }
            let codes = Set(rule.limits.statusCodes ?? [401, 403, 419, 422])
            guard codes.contains(access.status) else { return nil }
            await limiter.recordCounter(key: "brute:\(rule.id):\(access.ip)")
            let count = await limiter.counter(key: "brute:\(rule.id):\(access.ip)", window: TimeInterval(rule.limits.windowSeconds ?? 300))
            guard count >= (rule.limits.statusThreshold ?? 8) else { return nil }
            return decision(rule: rule, signature: nil, reason: "Falhas de autenticação: \(count)")
        case .httpStatusBurst:
            let codes = Set(rule.limits.statusCodes ?? [401, 403, 404])
            guard codes.contains(access.status) else { return nil }
            await limiter.recordCounter(key: "status:\(rule.id):\(access.ip)")
            let count = await limiter.counter(key: "status:\(rule.id):\(access.ip)", window: TimeInterval(rule.limits.windowSeconds ?? 120))
            guard count >= (rule.limits.statusThreshold ?? 30) else { return nil }
            return decision(rule: rule, signature: nil, reason: "Rajada de status HTTP: \(count)")
        case .sensitivePath, .maliciousUserAgent, .sqlInjection, .xss, .pathTraversal, .commandInjection, .laravelRoute:
            let signature = snapshot.signatures.first { signature in
                signature.category == rule.category && SignatureMatcher.matches(signature, access: access)
            }
            guard let signature else { return nil }
            return decision(rule: rule, signature: signature, reason: signature.description)
        }
    }

    private func decision(rule: DetectionRule, signature: Signature?, reason: String) -> DetectionDecision {
        let action: EnforcementAction
        if rule.useSignatureAction, let signature {
            action = signature.suggestedAction
        } else {
            action = rule.action
        }
        let severity = max(rule.severity, signature?.severity ?? rule.severity)
        let kind: EventKind = action.blocksTraffic ? .attack : .suspicious
        return DetectionDecision(
            kind: kind,
            severity: severity,
            action: action,
            ruleID: rule.id,
            signatureID: signature?.id,
            category: rule.category,
            reason: reason,
            banSeconds: rule.limits.banSeconds
        )
    }

    private func applyMode(_ decision: DetectionDecision, settings: AgentSettings) -> DetectionDecision {
        var updated = decision
        if settings.operatingMode == .dryRun && decision.action.blocksTraffic {
            updated.action = .dryRun
            updated.kind = .attack
        }
        if decision.action == .log {
            updated.kind = .suspicious
        }
        return updated
    }

    private func stronger(_ current: DetectionDecision?, _ candidate: DetectionDecision) -> DetectionDecision {
        guard let current else { return candidate }
        if candidate.severity != current.severity {
            return candidate.severity > current.severity ? candidate : current
        }
        return actionRank(candidate.action) > actionRank(current.action) ? candidate : current
    }

    private func actionRank(_ action: EnforcementAction) -> Int {
        switch action {
        case .log: 0
        case .dryRun: 1
        case .tempBan: 2
        case .permBan: 3
        }
    }

    private func isExcepted(_ rule: DetectionRule, access: ParsedAccess) -> Bool {
        if rule.exceptions.paths.contains(where: { access.path.hasPrefix($0) }) { return true }
        if rule.exceptions.cidrs.contains(where: { IPAddress.contains(cidr: $0, ip: access.ip) }) { return true }
        if rule.exceptions.userAgents.contains(where: { access.userAgent.localizedCaseInsensitiveContains($0) }) { return true }
        return false
    }

    private func routeMatches(_ path: String, prefixes: [String]) -> Bool {
        prefixes.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") || path.hasPrefix($0) }
    }
}
