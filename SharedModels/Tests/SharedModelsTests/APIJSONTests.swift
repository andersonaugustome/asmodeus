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
