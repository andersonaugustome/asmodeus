import Foundation

struct CountryOption: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }
}

enum CountryCatalog {
    private static let locale = Locale(identifier: "pt_BR")

    static let all: [CountryOption] = Locale.Region.isoRegions.compactMap { region in
        let normalized = region.identifier.uppercased()
        guard normalized.count == 2, normalized.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) else {
            return nil
        }
        guard let name = locale.localizedString(forRegionCode: normalized), !name.isEmpty else {
            return nil
        }
        return CountryOption(code: normalized, name: name)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    static func name(for code: String) -> String {
        locale.localizedString(forRegionCode: code.uppercased()) ?? code.uppercased()
    }
}
