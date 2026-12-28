import Foundation
import SharedModels

struct AgentAPIClient: Sendable {
    var baseURL: URL
    var token: String

    func health() async throws -> HealthResponse {
        try await get("/v1/health", authorized: false)
    }

    func status() async throws -> ServerStatus {
        try await get("/v1/status")
    }

    func events(limit: Int = 300) async throws -> [AccessEvent] {
        let page: EventPage = try await get("/v1/events?limit=\(limit)")
        return page.events
    }

    func metrics() async throws -> MetricsResponse {
        try await get("/v1/metrics?range=86400")
    }

    func bans() async throws -> [BanRecord] {
        try await get("/v1/bans")
    }

    func ban(_ request: BanRequest) async throws -> BanRecord {
        try await send("/v1/bans", method: "POST", body: request)
    }

    func unban(id: String) async throws {
        try await sendEmpty("/v1/bans/\(id)", method: "DELETE")
    }

    func whitelist() async throws -> [WhitelistEntry] {
        try await get("/v1/whitelist")
    }

    func addWhitelist(_ request: WhitelistRequest) async throws -> WhitelistEntry {
        try await send("/v1/whitelist", method: "POST", body: request)
    }

    func removeWhitelist(id: String) async throws {
        try await sendEmpty("/v1/whitelist/\(id)", method: "DELETE")
    }

    func allowedCountries() async throws -> [CountryAllow] {
        try await get("/v1/country-allows")
    }

    func addAllowedCountry(_ request: CountryAllowRequest) async throws -> CountryAllow {
        try await send("/v1/country-allows", method: "POST", body: request)
    }

    func removeAllowedCountry(id: String) async throws {
        try await sendEmpty("/v1/country-allows/\(id)", method: "DELETE")
    }

    func rules() async throws -> [DetectionRule] {
        try await get("/v1/rules")
    }

    func updateRule(_ rule: DetectionRule) async throws -> DetectionRule {
        try await send("/v1/rules/\(rule.id)", method: "PUT", body: rule)
    }

    func updateSettings(_ settings: AgentSettings) async throws -> AgentSettings {
        try await send("/v1/settings", method: "PUT", body: settings)
    }

    func signatures() async throws -> [Signature] {
        try await get("/v1/signatures")
    }

    func saveSignature(_ signature: Signature) async throws -> Signature {
        try await send("/v1/signatures", method: "POST", body: signature)
    }

    func overrideSignature(_ override: SignatureOverride) async throws {
        try await sendEmpty("/v1/signatures/\(override.id)/override", method: "PUT", body: override)
    }

    func testSignature(_ request: SignatureTestRequest) async throws -> SignatureTestResponse {
        try await send("/v1/signatures/test", method: "POST", body: request)
    }

    func feed() async throws -> FeedConfiguration {
        try await get("/v1/feed")
    }

    func updateFeed(_ request: FeedUpdateRequest) async throws -> FeedConfiguration {
        try await send("/v1/feed", method: "PUT", body: request)
    }

    func syncFeed() async throws -> FeedConfiguration {
        try await send("/v1/feed/sync", method: "POST", body: Optional<String>.none)
    }

    func stream() -> URLSessionWebSocketTask {
        var components = URLComponents(url: baseURL.appendingPathComponent("/v1/stream"), resolvingAgainstBaseURL: false)!
        components.scheme = "ws"
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return URLSession.shared.webSocketTask(with: request)
    }

    private func get<T: Decodable>(_ path: String, authorized: Bool = true) async throws -> T {
        var request = URLRequest(url: URL(string: path, relativeTo: baseURL)!)
        if authorized {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
        return try APIJSON.decoder().decode(T.self, from: data)
    }

    private func send<Body: Encodable, T: Decodable>(_ path: String, method: String, body: Body) async throws -> T {
        var request = URLRequest(url: URL(string: path, relativeTo: baseURL)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try APIJSON.encoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
        return try APIJSON.decoder().decode(T.self, from: data)
    }

    private func sendEmpty(_ path: String, method: String) async throws {
        var request = URLRequest(url: URL(string: path, relativeTo: baseURL)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
    }

    private func sendEmpty<Body: Encodable>(_ path: String, method: String, body: Body) async throws {
        var request = URLRequest(url: URL(string: path, relativeTo: baseURL)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try APIJSON.encoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
    }

    private static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw APIClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw APIClientError.http(http.statusCode, message)
        }
    }
}

enum APIClientError: LocalizedError {
    case invalidResponse
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Resposta inválida do agente"
        case .http(let code, let message): "Agente respondeu \(code): \(message)"
        }
    }
}
