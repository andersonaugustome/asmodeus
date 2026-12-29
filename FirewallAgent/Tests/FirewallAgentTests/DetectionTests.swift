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

@Test func parsesApacheErrorLogLine() {
    let line = #"[Tue Dec 29 09:31:00.123456 2026] [core:error] [pid 1234:tid 5678] [client 203.0.113.10:54321] AH00128: File does not exist: /var/www/html/missing"#
    let parsed = ApacheLogParser.parseErrorLogLine(line)
    #expect(parsed.ip == "203.0.113.10")
    #expect(parsed.path == "/var/www/html/missing")
    #expect(parsed.level == "core:error")
    #expect(parsed.timestamp != nil)
    #expect(ApacheLogParser.parseErrorLine(line)?.ip == "203.0.113.10")
}

@Test func apacheLogReaderSearchesAndCountsStatus() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("asmodeus-logs-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "dd/MMM/yyyy:HH:mm:ss Z"
    let now = formatter.string(from: Date())
    let access = directory.appendingPathComponent("access.log")
    let accessBody = """
    198.51.100.8 - - [\(now)] "GET /ok HTTP/1.1" 200 12 "-" "Mozilla/5.0"
    203.0.113.10 - - [\(now)] "GET /.env HTTP/1.1" 404 123 "-" "sqlmap/1.8"
    203.0.113.10 - - [\(now)] "GET /.git/config HTTP/1.1" 404 90 "-" "sqlmap/1.8"
    198.51.100.20 - - [\(now)] "GET /admin HTTP/1.1" 403 44 "-" "Mozilla/5.0"

    """
    try accessBody.write(to: access, atomically: true, encoding: .utf8)

    let page = ApacheLogReader.page(source: .access, path: access.path, query: "sqlmap", status: 404, limit: 10)
    #expect(page.readable)
    #expect(page.entries.count == 2)
    #expect(page.entries.first?.path == "/.git/config")
    #expect(page.entries.allSatisfy { $0.ip == "203.0.113.10" })

    let stats = ApacheLogReader.stats(path: access.path, rangeSeconds: 86_400)
    #expect(stats.total == 4)
    #expect(stats.status404 == 2)
    #expect(stats.status403 == 1)
    #expect(stats.top404Paths.first?.path == "/.env" || stats.top404Paths.first?.path == "/.git/config")
    #expect(stats.top404IPs.first?.ip == "203.0.113.10")
    #expect(stats.top403IPs.first?.ip == "198.51.100.20")

    let error = directory.appendingPathComponent("error.log")
    let errorBody = """
    [Tue Dec 29 09:31:00.123456 2026] [core:error] [pid 11] [client 203.0.113.10:99] AH00128: File does not exist: /var/www/html/.env
    [Tue Dec 29 09:32:00.123456 2026] [authz_core:error] [pid 11] [client 198.51.100.20:77] AH01630: client denied by server configuration: /var/www/admin

    """
    try errorBody.write(to: error, atomically: true, encoding: .utf8)
    let errors = ApacheLogReader.page(source: .error, path: error.path, query: "", status: 403, limit: 10)
    #expect(errors.entries.count == 1)
    #expect(errors.entries.first?.ip == "198.51.100.20")
    #expect(errors.entries.first?.path == "/var/www/admin")
}

@Test func parsesSSHLoginFailures() {
    let failed = "Dec 28 18:19:13 server-grupocaptura sshd[1695270]: Failed password for root from 160.155.16.199 port 41107 ssh2"
    let invalid = "Dec 28 18:19:14 server-grupocaptura sshd[1695270]: Failed password for invalid user admin from 2001:db8::9 port 41107 ssh2"
    let accepted = "Dec 28 18:55:43 server-grupocaptura sshd[1707825]: Accepted password for root from 198.51.100.20 port 54639 ssh2"
    let pam = "Dec 28 18:19:11 server-grupocaptura sshd[1695270]: pam_unix(sshd:auth): authentication failure; logname= uid=0 euid=0 tty=ssh ruser= rhost=160.155.16.199  user=root"
    #expect(SSHLogParser.parseFailure(failed)?.ip == "160.155.16.199")
    #expect(SSHLogParser.parseFailure(failed)?.path == "/ssh")
    #expect(SSHLogParser.parseFailure(invalid)?.ip == "2001:db8::9")
    #expect(SSHLogParser.parseFailure(accepted) == nil)
    #expect(SSHLogParser.parseFailure(pam) == nil)
}

@Test func sshLoginFailuresBanAfterThreshold() async {
    let access = ParsedAccess(
        ip: "198.51.100.44",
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
    let rule = DetectionRule(
        id: "brute.ssh",
        name: "Erros de login SSH",
        category: .bruteForce,
        severity: .critical,
        action: .tempBan,
        useSignatureAction: false,
        limits: RuleLimits(windowSeconds: 300, statusCodes: [401], statusThreshold: 5, banSeconds: 900, routes: ["/ssh"])
    )
    let snapshot = RuleSnapshot(
        rules: [rule],
        signatures: [],
        whitelist: [],
        allowedCountries: [],
        settings: AgentSettings(operatingMode: .active)
    )
    let engine = DetectionEngine()
    let limiter = RateLimiter()
    var last = DetectionDecision(kind: .access, severity: .info, action: .log, ruleID: nil, signatureID: nil, category: nil, reason: "", banSeconds: nil)
    for _ in 0..<4 {
        last = await engine.evaluate(access: access, snapshot: snapshot, limiter: limiter)
    }
    #expect(last.action == .log)
    last = await engine.evaluate(access: access, snapshot: snapshot, limiter: limiter)
    #expect(last.action == .tempBan)
    #expect(last.ruleID == "brute.ssh")
}

@Test func cidrWhitelistContainsAddress() {
    #expect(IPAddress.contains(cidr: "127.0.0.0/8", ip: "127.0.0.1"))
    #expect(IPAddress.contains(cidr: "203.0.113.0/24", ip: "203.0.113.10"))
    #expect(!IPAddress.contains(cidr: "203.0.113.0/24", ip: "198.51.100.10"))
}

@Test func allowedCountryListBansOthersUnlessWhitelisted() async {
    let access = ParsedAccess(
        ip: "198.51.100.20",
        timestamp: Date(),
        method: "GET",
        target: "/",
        path: "/",
        query: "",
        status: 200,
        bytes: 0,
        referer: "",
        userAgent: "Mozilla/5.0",
        source: "access.log"
    )
    let snapshot = RuleSnapshot(
        rules: [],
        signatures: [],
        whitelist: [],
        allowedCountries: [CountryAllow(countryCode: "BR", note: "teste")],
        settings: AgentSettings(operatingMode: .active)
    )
    let decision = await DetectionEngine().evaluate(
        access: access,
        snapshot: snapshot,
        limiter: RateLimiter(),
        countryCode: "cn"
    )
    #expect(decision.action == .tempBan)
    #expect(decision.ruleID == "country.CN")

    let permitted = await DetectionEngine().evaluate(
        access: access,
        snapshot: snapshot,
        limiter: RateLimiter(),
        countryCode: "BR"
    )
    #expect(permitted.action == .log)

    var open = snapshot
    open.allowedCountries = []
    let unrestricted = await DetectionEngine().evaluate(
        access: access,
        snapshot: open,
        limiter: RateLimiter(),
        countryCode: "CN"
    )
    #expect(unrestricted.action == .log)

    var allowed = snapshot
    allowed.whitelist = [WhitelistEntry(cidr: "198.51.100.20/32", note: "admin")]
    let skipped = await DetectionEngine().evaluate(
        access: access,
        snapshot: allowed,
        limiter: RateLimiter(),
        countryCode: "CN"
    )
    #expect(skipped.action == .log)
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

@Test func parsesHostCPUAndMemory() {
    let cpu = HostMonitor.parseCPU("cpu  100 0 50 800 50 0 0 0\ncpu0 1 0 1 8 0 0 0 0\n")
    #expect(cpu?.idle == 850)
    #expect(cpu?.total == 1000)
    let memory = HostMonitor.parseMemory("MemTotal:       4000000 kB\nMemFree:         500000 kB\nMemAvailable:   1500000 kB\n")
    #expect(memory?.total == 4_000_000 * 1024)
    #expect(memory?.available == 1_500_000 * 1024)
}
