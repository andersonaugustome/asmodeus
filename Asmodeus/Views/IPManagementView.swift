import SharedModels
import SwiftUI

private enum BanListFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case temporary = "Temporários"
    case permanent = "Permanentes"
    var id: String { rawValue }
}

struct IPManagementView: View {
    @EnvironmentObject private var model: AppModel
    @State private var cidr = ""
    @State private var note = ""
    @State private var banIP = ""
    @State private var banQuery = ""
    @State private var banFilter: BanListFilter = .all
    @State private var countryCode = ""
    @State private var countryNote = ""
    @State private var countryQuery = ""

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("IPS BANIDOS")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Palette.magenta)
                        Spacer()
                        Text(banCountLabel)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    TextField("Filtrar IP, motivo ou regra", text: $banQuery)
                    Picker("Filtro de bans", selection: $banFilter) {
                        ForEach(BanListFilter.allCases) { filter in
                            Text(filter.rawValue).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    HStack {
                        TextField("IP para banir", text: $banIP)
                        Button("Ban permanente") {
                            Task { await model.ban(ip: banIP, permanent: true) }
                        }
                    }
                    if filteredBans.isEmpty {
                        Text(model.bans.isEmpty ? "Nenhum IP banido." : "Nenhum IP banido corresponde ao filtro.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    } else {
                        List(filteredBans) { ban in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(ban.ip).font(.system(.body, design: .monospaced))
                                    Text(ban.reason).font(.caption).foregroundStyle(.secondary)
                                    if let rule = ban.sourceRuleID, !rule.isEmpty {
                                        Text(rule)
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let remaining = ban.remainingSeconds {
                                    Text("\(remaining)s")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(Palette.amber)
                                } else {
                                    Text("permanente").font(.caption).foregroundStyle(Palette.magenta)
                                }
                                Button("Desbanir") {
                                    Task { await model.unban(ban) }
                                }
                            }
                        }
                    }
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("PAÍSES PERMITIDOS")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.cyan)
                    Text("Com a lista vazia, todos os países entram. Com países na lista, só esses acessam. País sem GeoIP também é barrado. A whitelist continua liberando o IP.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Buscar país", text: $countryQuery)
                    Picker("País", selection: $countryCode) {
                        Text("Escolher país").tag("")
                        ForEach(selectableCountries) { country in
                            Text("\(flagEmoji(for: country.code)) \(country.name) (\(country.code))")
                                .tag(country.code)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    HStack {
                        TextField("Nota", text: $countryNote)
                        Button("Permitir") {
                            Task {
                                if await model.addAllowedCountry(countryCode: countryCode, note: countryNote) {
                                    countryCode = ""
                                    countryNote = ""
                                    countryQuery = ""
                                }
                            }
                        }
                        .disabled(countryCode.isEmpty)
                    }
                    List(model.allowedCountries) { entry in
                        HStack {
                            Text(flagEmoji(for: entry.countryCode))
                            VStack(alignment: .leading) {
                                Text(CountryCatalog.name(for: entry.countryCode))
                                Text(entry.note.isEmpty ? entry.countryCode : "\(entry.countryCode) · \(entry.note)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remover") {
                                Task { await model.removeAllowedCountry(entry) }
                            }
                        }
                    }
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("WHITELIST")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.cyan)
                    HStack {
                        TextField("IP ou CIDR", text: $cidr)
                        TextField("Nota", text: $note)
                        Button("Adicionar") {
                            Task {
                                await model.addWhitelist(cidr: cidr, note: note)
                                cidr = ""
                                note = ""
                            }
                        }
                    }
                    List(model.whitelist) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.cidr).font(.system(.body, design: .monospaced))
                                Text(entry.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if entry.system {
                                Text("sistema").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button("Remover") {
                                    Task { await model.removeWhitelist(entry) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var filteredBans: [BanRecord] {
        let query = banQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.bans.filter { ban in
            switch banFilter {
            case .all:
                break
            case .temporary:
                guard ban.kind == .temporary else { return false }
            case .permanent:
                guard ban.kind == .permanent else { return false }
            }
            guard !query.isEmpty else { return true }
            return ban.ip.localizedStandardContains(query)
                || ban.reason.localizedStandardContains(query)
                || (ban.sourceRuleID?.localizedStandardContains(query) ?? false)
        }
    }

    private var banCountLabel: String {
        if filteredBans.count == model.bans.count {
            return "\(model.bans.count)"
        }
        return "\(filteredBans.count) de \(model.bans.count)"
    }

    private var selectableCountries: [CountryOption] {
        let allowed = Set(model.allowedCountries.map { $0.countryCode.uppercased() })
        let query = countryQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var countries = CountryCatalog.all.filter { country in
            guard !allowed.contains(country.code) else { return false }
            guard !query.isEmpty else { return true }
            return country.name.localizedStandardContains(query) || country.code.localizedStandardContains(query)
        }
        if !countryCode.isEmpty,
           !countries.contains(where: { $0.code == countryCode }),
           let selected = CountryCatalog.all.first(where: { $0.code == countryCode }) {
            countries.insert(selected, at: 0)
        }
        return countries
    }
}
