import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdWebSocket
import NIOCore
import SharedModels

enum APIServer {
    static func queryValue(named name: String, in rawPath: String) -> String? {
        guard let query = rawPath.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
        for pair in query.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard parts.first.map(String.init) == name else { continue }
            let value = parts.count > 1 ? String(parts[1]) : ""
            return value.removingPercentEncoding ?? value
        }
        return nil
    }

    static func run(configuration: AgentConfiguration, runtime: AgentRuntime, hub: EventHub) async throws {
        let router = Router()
        let token = configuration.apiToken

        router.get("/v1/health") { _, _ -> HealthResponse in
            HealthResponse(ok: true, service: "firewall-agent", bind: "\(configuration.bindHost):\(configuration.port)")
        }

        router.add(middleware: BearerAuthMiddleware(token: token))
        router.add(middleware: AgentErrorMiddleware())

        router.get("/v1/status") { _, _ -> ServerStatus in
            await runtime.status()
        }
        router.get("/v1/events") { request, _ -> EventPage in
            let limit = Int(request.uri.queryParameters["limit"].map(String.init) ?? "200") ?? 200
            let kind = request.uri.queryParameters["kind"].flatMap { EventKind(rawValue: String($0)) }
            let since = request.uri.queryParameters["since"].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
            let events = try await runtime.events(since: since, kind: kind, limit: limit)
            return EventPage(events: events)
        }
        router.get("/v1/metrics") { request, _ -> MetricsResponse in
            let range = Int(request.uri.queryParameters["range"].map(String.init) ?? "86400") ?? 86_400
            return try await runtime.metrics(rangeSeconds: min(max(range, 60), 604_800))
        }
        router.get("/v1/logs") { request, _ -> ApacheLogPage in
            let sourceRaw = request.uri.queryParameters["source"].map(String.init) ?? ApacheLogSource.access.rawValue
            guard let source = ApacheLogSource(rawValue: sourceRaw) else {
                throw HTTPError(.badRequest, message: "source deve ser access ou error")
            }
            let query = String((request.uri.queryParameters["q"].map(String.init) ?? "").prefix(200))
            let status = request.uri.queryParameters["status"].flatMap { Int($0) }
            if let status, !(100...599).contains(status) {
                throw HTTPError(.badRequest, message: "status HTTP inválido")
            }
            let limit = Int(request.uri.queryParameters["limit"].map(String.init) ?? "\(ApacheLogReader.defaultLimit)") ?? ApacheLogReader.defaultLimit
            let path = source == .error ? configuration.errorLogPath : configuration.accessLogPath
            return ApacheLogReader.page(source: source, path: path, query: query, status: status, limit: limit)
        }
        router.get("/v1/logs/stats") { request, _ -> ApacheLogStats in
            let range = Int(request.uri.queryParameters["range"].map(String.init) ?? "86400") ?? 86_400
            return ApacheLogReader.stats(
                path: configuration.accessLogPath,
                rangeSeconds: min(max(range, 60), 604_800)
            )
        }
        router.get("/v1/bans") { _, _ -> [BanRecord] in
            try await runtime.listBans()
        }
        router.post("/v1/bans") { request, context -> BanRecord in
            let body = try await request.decode(as: BanRequest.self, context: context)
            return try await runtime.ban(body)
        }
        router.delete("/v1/bans/{id}") { _, context -> HTTPResponse.Status in
            guard let id = context.parameters.get("id") else { throw HTTPError(.badRequest, message: "id ausente") }
            try await runtime.unban(id: id)
            return .noContent
        }
        router.get("/v1/whitelist") { _, _ -> [WhitelistEntry] in
            await runtime.listWhitelist()
        }
        router.post("/v1/whitelist") { request, context -> WhitelistEntry in
            let body = try await request.decode(as: WhitelistRequest.self, context: context)
            return try await runtime.addWhitelist(body)
        }
        router.delete("/v1/whitelist/{id}") { _, context -> HTTPResponse.Status in
            guard let id = context.parameters.get("id") else { throw HTTPError(.badRequest, message: "id ausente") }
            try await runtime.removeWhitelist(id: id)
            return .noContent
        }
        router.get("/v1/country-allows") { _, _ -> [CountryAllow] in
            await runtime.listAllowedCountries()
        }
        router.post("/v1/country-allows") { request, context -> CountryAllow in
            let body = try await request.decode(as: CountryAllowRequest.self, context: context)
            return try await runtime.addAllowedCountry(body)
        }
        router.delete("/v1/country-allows/{id}") { _, context -> HTTPResponse.Status in
            guard let id = context.parameters.get("id") else { throw HTTPError(.badRequest, message: "id ausente") }
            try await runtime.removeAllowedCountry(id: id)
            return .noContent
        }
        router.get("/v1/rules") { _, _ -> [DetectionRule] in
            await runtime.listRules()
        }
        router.put("/v1/rules/{id}") { request, context -> DetectionRule in
            let body = try await request.decode(as: DetectionRule.self, context: context)
            guard context.parameters.get("id") == body.id else {
                throw HTTPError(.badRequest, message: "id da rota difere do corpo")
            }
            return try await runtime.updateRule(body)
        }
        router.put("/v1/settings") { request, context -> AgentSettings in
            let body = try await request.decode(as: AgentSettings.self, context: context)
            return try await runtime.updateSettings(body)
        }
        router.get("/v1/signatures") { _, _ -> [Signature] in
            await runtime.listSignatures()
        }
        router.post("/v1/signatures") { request, context -> Signature in
            let body = try await request.decode(as: Signature.self, context: context)
            return try await runtime.saveLocalSignature(body)
        }
        router.delete("/v1/signatures/{id}") { _, context -> HTTPResponse.Status in
            guard let id = context.parameters.get("id") else { throw HTTPError(.badRequest, message: "id ausente") }
            try await runtime.deleteLocalSignature(id: id)
            return .noContent
        }
        router.put("/v1/signatures/{id}/override") { request, context -> HTTPResponse.Status in
            let body = try await request.decode(as: SignatureOverride.self, context: context)
            guard context.parameters.get("id") == body.id else {
                throw HTTPError(.badRequest, message: "id da rota difere do corpo")
            }
            try await runtime.saveOverride(body)
            return .noContent
        }
        router.post("/v1/signatures/test") { request, context -> SignatureTestResponse in
            let body = try await request.decode(as: SignatureTestRequest.self, context: context)
            return await runtime.testSignature(body)
        }
        router.get("/v1/feed") { _, _ -> FeedConfiguration in
            await runtime.feedConfiguration()
        }
        router.put("/v1/feed") { request, context -> FeedConfiguration in
            let body = try await request.decode(as: FeedUpdateRequest.self, context: context)
            return try await runtime.updateFeed(body)
        }
        router.post("/v1/feed/sync") { _, _ -> FeedConfiguration in
            try await runtime.synchronizeFeed()
        }

        let app = Application(
            router: router,
            server: .http1WebSocketUpgrade { request, _, _ in
                let rawPath = request.path ?? ""
                let pathOnly = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath
                guard pathOnly == "/v1/stream" else { return .dontUpgrade }
                let header = request.headerFields[.authorization] ?? ""
                let queryToken = Self.queryValue(named: "token", in: rawPath) ?? ""
                let presented = header.hasPrefix("Bearer ") ? String(header.dropFirst(7)) : queryToken
                guard ConstantTime.equals(presented, token) else { return .dontUpgrade }
                return .upgrade([:]) { inbound, outbound, _ in
                    let stream = await hub.subscribe()
                    let hello = StreamMessage(type: .hello, status: await runtime.status())
                    if let payload = try? String(data: APIJSON.encoder().encode(hello), encoding: .utf8) {
                        try await outbound.write(.text(payload))
                    }
                    let writer = Task {
                        for await message in stream {
                            guard let payload = try? String(data: APIJSON.encoder().encode(message), encoding: .utf8) else { continue }
                            try await outbound.write(.text(payload))
                        }
                    }
                    for try await _ in inbound {}
                    writer.cancel()
                }
            },
            configuration: .init(address: .hostname(configuration.bindHost, port: configuration.port), serverName: "firewall-agent")
        )
        try await app.runService()
    }
}

struct AgentErrorMiddleware<Context: RequestContext>: RouterMiddleware {
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        do {
            return try await next(request, context)
        } catch let error as AgentError {
            let status: HTTPResponse.Status
            switch error {
            case .notFound:
                status = .notFound
            case .rejected, .invalidConfiguration, .publicBindForbidden, .feed:
                status = .badRequest
            }
            throw HTTPError(status, message: error.description)
        }
    }
}

struct BearerAuthMiddleware<Context: RequestContext>: RouterMiddleware {
    let token: String

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        if request.uri.path == "/v1/health" {
            return try await next(request, context)
        }
        let header = request.headers[.authorization] ?? ""
        let presented = header.hasPrefix("Bearer ") ? String(header.dropFirst(7)) : ""
        guard ConstantTime.equals(presented, token) else {
            throw HTTPError(.unauthorized, message: "Token inválido")
        }
        return try await next(request, context)
    }
}

extension HealthResponse: ResponseEncodable {}
extension ServerStatus: ResponseEncodable {}
extension EventPage: ResponseEncodable {}
extension MetricsResponse: ResponseEncodable {}
extension ApacheLogPage: ResponseEncodable {}
extension ApacheLogStats: ResponseEncodable {}
extension BanRecord: ResponseEncodable {}
extension WhitelistEntry: ResponseEncodable {}
extension CountryAllow: ResponseEncodable {}
extension DetectionRule: ResponseEncodable {}
extension AgentSettings: ResponseEncodable {}
extension Signature: ResponseEncodable {}
extension SignatureTestResponse: ResponseEncodable {}
extension FeedConfiguration: ResponseEncodable {}
