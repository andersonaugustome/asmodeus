import Foundation
import Testing
@testable import FirewallAgentCore
import SharedModels

@Test func parsesCombinedApacheLine() {
    let line = #"203.0.113.10 - - [28/Dec/2026:16:00:00 -0300] "GET /.env HTTP/1.1" 404 123 "-" "sqlmap/1.8""#
    let parsed = ApacheLogParser.parseAccessLine(line)
    #expect(parsed?.ip == "203.0.113.10")
    #expect(parsed?.path == "/.env")
    #expect(parsed?.status == 404)
    #expect(parsed?.userAgent == "sqlmap/1.8")
}

@Test func cidrWhitelistContainsAddress() {
    #expect(IPAddress.contains(cidr: "127.0.0.0/8", ip: "127.0.0.1"))
    #expect(IPAddress.contains(cidr: "203.0.113.0/24", ip: "203.0.113.10"))
    #expect(!IPAddress.contains(cidr: "203.0.113.0/24", ip: "198.51.100.10"))
}

@Test func sensitivePathSignatureMatches() {
    let signature = Signature(
        id: "path.env",
        category: .sensitivePath,
        pattern: "/.env",
        matchType: .contains,
        targets: [.path],
        severity: .critical,
        suggestedAction: .tempBan,
        description: "env"
    )
    let access = ParsedAccess(
        ip: "203.0.113.10",
        timestamp: Date(),
        method: "GET",
        target: "/.env",
        path: "/.env",
        query: "",
        status: 404,
        bytes: 0,
        referer: "",
        userAgent: "Mozilla/5.0",
        source: "access.log"
    )
    #expect(SignatureMatcher.matches(signature, access: access))
}

@Test func localOverrideSurvivesFeedReload() {
    let feed = [
        Signature(id: "path.env", category: .sensitivePath, pattern: "/.env", matchType: .contains, targets: [.path], severity: .critical, suggestedAction: .tempBan, description: "feed")
    ]
    let overrides = [SignatureOverride(id: "path.env", enabled: false, suggestedAction: .log)]
    let merged = SignatureMerge.effective(feed: feed, local: [], overrides: overrides)
    #expect(merged.first?.enabled == false)
    #expect(merged.first?.suggestedAction == .log)
    #expect(merged.first?.source == .override)
}

@Test func bundledFeedValidates() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("rules-feed")
    let loaded = try FeedLoader.load(from: root.path)
    #expect(loaded.signatures.count >= 10)
    #expect(loaded.manifest.schemaVersion == 1)
}
