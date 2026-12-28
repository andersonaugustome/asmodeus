import Foundation
import SharedModels

enum FeedLoader {
    static let supportedSchema = 1

    static func load(from directory: String) throws -> (manifest: FeedManifest, signatures: [Signature]) {
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let manifestURL = root.appendingPathComponent("manifest.json")
        let manifestData = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(FeedManifest.self, from: manifestData)
        guard manifest.schemaVersion == supportedSchema else {
            throw AgentError.feed("schemaVersion \(manifest.schemaVersion) não suportado")
        }
        guard !manifest.files.isEmpty else {
            throw AgentError.feed("manifest.json não lista arquivos de assinatura")
        }

        var signatures: [Signature] = []
        var seen = Set<String>()
        for relative in manifest.files {
            guard isSafeRelativePath(relative) else {
                throw AgentError.feed("Caminho de feed rejeitado: \(relative)")
            }
            let fileURL = root.appendingPathComponent(relative)
            let data = try Data(contentsOf: fileURL)
            let file = try JSONDecoder().decode(SignatureFile.self, from: data)
            guard file.schemaVersion == supportedSchema else {
                throw AgentError.feed("Arquivo \(relative) usa schema incompatível")
            }
            for signature in file.signatures {
                try SignatureMatcher.validate(signature)
                guard signature.category == file.category else {
                    throw AgentError.feed("Categoria divergente em \(signature.id)")
                }
                guard seen.insert(signature.id).inserted else {
                    throw AgentError.feed("Assinatura duplicada: \(signature.id)")
                }
                var stored = signature
                stored.source = .feed
                signatures.append(stored)
            }
        }
        return (manifest, signatures)
    }

    static func isSafeRelativePath(_ path: String) -> Bool {
        if path.hasPrefix("/") || path.contains("..") || path.contains("\\") { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/"))
        return path.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

enum DefaultCatalog {
    static func rules(tempBanSeconds: Int) -> [DetectionRule] {
        [
            DetectionRule(
                id: "rate.global",
                name: "Rate limit global por IP",
                category: .rateLimit,
                severity: .high,
                action: .tempBan,
                useSignatureAction: false,
                priority: 20,
                limits: RuleLimits(requestsPerSecond: 20, requestsPerMinute: 240, windowSeconds: 60, banSeconds: tempBanSeconds)
            ),
            DetectionRule(
                id: "brute.ssh",
                name: "Erros de login SSH",
                category: .bruteForce,
                severity: .critical,
                action: .tempBan,
                useSignatureAction: false,
                priority: 8,
                limits: RuleLimits(
                    windowSeconds: 300,
                    statusCodes: [401],
                    statusThreshold: 5,
                    banSeconds: tempBanSeconds,
                    routes: ["/ssh"]
                )
            ),
            DetectionRule(
                id: "brute.laravel",
                name: "Brute force em login Laravel",
                category: .bruteForce,
                severity: .critical,
                action: .tempBan,
                useSignatureAction: false,
                priority: 10,
                limits: RuleLimits(
                    windowSeconds: 300,
                    statusCodes: [401, 403, 419, 422],
                    statusThreshold: 8,
                    banSeconds: tempBanSeconds,
                    routes: ["/login", "/api/login", "/api/v1/login", "/sanctum/token"]
                )
            ),
            DetectionRule(
                id: "status.burst",
                name: "Rajada de 401/403/404",
                category: .httpStatusBurst,
                severity: .medium,
                action: .tempBan,
                useSignatureAction: false,
                priority: 40,
                limits: RuleLimits(windowSeconds: 120, statusCodes: [401, 403, 404], statusThreshold: 30, banSeconds: tempBanSeconds)
            ),
            DetectionRule(
                id: "path.sensitive",
                name: "Rotas e arquivos sensíveis",
                category: .sensitivePath,
                severity: .high,
                action: .tempBan,
                priority: 15
            ),
            DetectionRule(
                id: "ua.scanner",
                name: "User-Agent de scanner",
                category: .maliciousUserAgent,
                severity: .high,
                action: .tempBan,
                priority: 25
            ),
            DetectionRule(
                id: "waf.sqli",
                name: "SQL Injection na URL",
                category: .sqlInjection,
                severity: .critical,
                action: .tempBan,
                priority: 5
            ),
            DetectionRule(
                id: "waf.xss",
                name: "XSS na URL",
                category: .xss,
                severity: .high,
                action: .tempBan,
                priority: 6
            ),
            DetectionRule(
                id: "waf.traversal",
                name: "Path traversal",
                category: .pathTraversal,
                severity: .critical,
                action: .tempBan,
                priority: 4
            ),
            DetectionRule(
                id: "waf.cmdi",
                name: "Command injection na URL",
                category: .commandInjection,
                severity: .critical,
                action: .tempBan,
                priority: 3
            ),
            DetectionRule(
                id: "laravel.surface",
                name: "Superfície administrativa Laravel",
                category: .laravelRoute,
                severity: .medium,
                action: .log,
                priority: 50
            )
        ]
    }

    static func systemWhitelist() -> [WhitelistEntry] {
        [
            WhitelistEntry(id: "system-loopback-v4", cidr: "127.0.0.0/8", note: "Loopback IPv4", system: true),
            WhitelistEntry(id: "system-loopback-v6", cidr: "::1/128", note: "Loopback IPv6", system: true)
        ]
    }
}
