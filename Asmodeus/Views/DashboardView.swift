import Charts
import SharedModels
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            header
            metricRow
            HStack(alignment: .top, spacing: 14) {
                globeCard
                sideColumn
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("CENTRO DE OPERAÇÃO")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Palette.cyan)
                Text(model.selectedServer?.name ?? "Sem servidor")
                    .font(.largeTitle.weight(.semibold))
            }
            Spacer()
            Picker("Filtro", selection: $model.globeFilter) {
                ForEach(GlobeFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)
            Picker("Janela", selection: $model.timeWindow) {
                ForEach(TimeWindow.allCases) { window in
                    Text(window.rawValue).tag(window)
                }
            }
            .frame(width: 120)
            Toggle("Auto-rotação", isOn: $model.autoRotate)
                .toggleStyle(.switch)
        }
    }

    private var metricRow: some View {
        HStack(spacing: 12) {
            metric("Requisições hoje", "\(model.status?.requestsToday ?? 0)", Palette.cyan)
            metric("Bloqueios hoje", "\(model.status?.blockedToday ?? 0)", Palette.magenta)
            metric("Bans ativos", "\(model.status?.activeBans ?? 0)", Palette.amber)
            metric("Feed", model.status?.feed.lastCommit?.prefix(8).description ?? "—", Palette.cyan)
            metric("Modo", model.status?.operatingMode.rawValue ?? "—", model.status?.operatingMode == .active ? Palette.magenta : Palette.amber)
        }
    }

    private func metric(_ title: String, _ value: String, _ color: Color) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(.title2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var globeCard: some View {
        GlassCard(padding: 8) {
            ZStack(alignment: .topLeading) {
                GlobeSceneView(
                    events: model.filteredEvents,
                    server: model.status?.serverLocation,
                    autoRotate: model.autoRotate
                ) { event in
                    model.selectedEvent = event
                }
                .frame(minHeight: 460)
                Text(model.status?.geoDatabaseLoaded == true ? "GeoIP local" : "GeoIP aguardando GeoLite2")
                    .font(.system(.caption, design: .monospaced))
                    .padding(8)
            }
        }
        .popover(item: $model.selectedEvent) { event in
            EventPopover(event: event)
                .environmentObject(model)
        }
    }

    private var sideColumn: some View {
        VStack(spacing: 12) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ACESSOS E BLOQUEIOS")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Chart(model.metrics.points) { point in
                        LineMark(x: .value("Minuto", point.date), y: .value("Req", point.requests))
                            .foregroundStyle(Palette.cyan)
                        LineMark(x: .value("Minuto", point.date), y: .value("Bloq", point.blocked))
                            .foregroundStyle(Palette.magenta)
                    }
                    .frame(height: 160)
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("CATEGORIAS")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Chart(model.metrics.categories) { item in
                        BarMark(x: .value("Qtd", item.count), y: .value("Categoria", item.category.rawValue))
                            .foregroundStyle(Palette.amber)
                    }
                    .frame(height: 150)
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TOP PAÍSES")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    ForEach(model.status?.topAttackCountries ?? []) { country in
                        HStack {
                            Text(flagEmoji(for: country.countryCode))
                            Text(country.countryName)
                            Spacer()
                            Text("\(country.count)")
                                .font(.system(.body, design: .monospaced))
                        }
                    }
                    if model.status?.topAttackCountries.isEmpty != false {
                        Text("Sem ataques geolocalizados hoje.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 320)
    }
}

struct EventPopover: View {
    @EnvironmentObject private var model: AppModel
    var event: AccessEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(flagEmoji(for: event.geo?.countryCode)) \(event.ip)")
                .font(.system(.headline, design: .monospaced))
            Text([event.geo?.city, event.geo?.countryName].compactMap { $0 }.joined(separator: ", "))
            Text("\(event.method) \(event.path)")
                .font(.system(.body, design: .monospaced))
            Text(event.reason)
                .foregroundStyle(event.kind.tint)
            HStack {
                Button("Banir") {
                    Task { await model.ban(ip: event.ip, permanent: true) }
                }
                Button("Whitelist") {
                    Task { await model.addWhitelist(cidr: event.ip, note: "Adicionado pelo globo") }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}
