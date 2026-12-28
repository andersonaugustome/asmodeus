import Foundation
import SharedModels

actor GeoIPService {
    private var city: MMDBDatabase?
    private var asn: MMDBDatabase?
    private var cache: [String: GeoPoint?] = [:]
    private let cacheLimit = 8_192

    var cityLoaded: Bool { city != nil }

    func load(cityPath: String, asnPath: String) {
        city = try? MMDBDatabase(contentsOf: cityPath)
        asn = try? MMDBDatabase(contentsOf: asnPath)
        cache.removeAll()
    }

    func resolve(_ ip: String) -> GeoPoint? {
        if let cached = cache[ip] {
            return cached
        }
        let resolved = lookup(ip)
        if cache.count >= cacheLimit {
            cache.removeAll(keepingCapacity: true)
        }
        cache[ip] = resolved
        return resolved
    }

    private func lookup(_ ip: String) -> GeoPoint? {
        guard !IPAddress.isPrivateOrLocal(ip) else { return nil }
        let cityRecord = try? city?.lookup(ip)
        let asnRecord = try? asn?.lookup(ip)
        let latitude = cityRecord?.path(["location", "latitude"])?.doubleValue
        let longitude = cityRecord?.path(["location", "longitude"])?.doubleValue
        let countryCode = cityRecord?.path(["country", "iso_code"])?.stringValue
            ?? cityRecord?.path(["registered_country", "iso_code"])?.stringValue
        let countryName = cityRecord?.path(["country", "names", "en"])?.stringValue
            ?? cityRecord?.path(["registered_country", "names", "en"])?.stringValue
        let cityName = cityRecord?.path(["city", "names", "en"])?.stringValue
        let asnNumber = asnRecord?["autonomous_system_number"]?.uintValue.map(Int.init)
        let asnOrg = asnRecord?["autonomous_system_organization"]?.stringValue
        guard let latitude, let longitude else {
            if countryCode == nil && asnNumber == nil { return nil }
            return GeoPoint(
                latitude: 0,
                longitude: 0,
                countryCode: countryCode,
                countryName: countryName,
                city: cityName,
                asn: asnNumber,
                asnOrganization: asnOrg
            )
        }
        return GeoPoint(
            latitude: latitude,
            longitude: longitude,
            countryCode: countryCode,
            countryName: countryName,
            city: cityName,
            asn: asnNumber,
            asnOrganization: asnOrg
        )
    }
}
