import Foundation
import Testing
@testable import SharedModels

@Test func roundTripAccessEvent() throws {
    let event = AccessEvent(
        kind: .blocked,
        ip: "203.0.113.10",
        method: "GET",
        path: "/.env",
        status: 404,
        severity: .critical,
        action: .dryRun,
        geo: GeoPoint(latitude: -23.5, longitude: -46.6, countryCode: "BR", countryName: "Brazil", city: "São Paulo")
    )
    let data = try APIJSON.encoder().encode(event)
    let decoded = try APIJSON.decoder().decode(AccessEvent.self, from: data)
    #expect(decoded.ip == "203.0.113.10")
    #expect(decoded.geo?.city == "São Paulo")
    #expect(decoded.kind == .blocked)
}

@Test func roundTripApacheLogPage() throws {
    let page = ApacheLogPage(
        source: .access,
        path: "/var/log/apache2/access.log",
        entries: [
            ApacheLogEntry(
                id: "access-0",
                source: .access,
                raw: "line",
                ip: "203.0.113.10",
                path: "/.env",
                status: 404
            )
        ],
        scannedLines: 1,
        truncated: false,
        hasMore: false,
        fileExists: true,
        readable: true
    )
    let data = try APIJSON.encoder().encode(page)
    let decoded = try APIJSON.decoder().decode(ApacheLogPage.self, from: data)
    #expect(decoded.entries.first?.status == 404)
    #expect(decoded.entries.first?.ip == "203.0.113.10")
}
