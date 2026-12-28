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
            Toggle("Auto-rotação", isOn: $model.autoRotate)
                .toggleStyle(.switch)
        }
    }

    private var metricRow: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                metric("Requisições hoje", "\(model.status?.requestsToday ?? 0)", Palette.cyan)
                metric("Bloqueios hoje", "\(model.status?.blockedToday ?? 0)", Palette.magenta)
                metric("Bans ativos", "\(model.status?.activeBans ?? 0)", Palette.amber)
                metric("Feed", model.status?.feed.lastCommit?.prefix(8).description ?? "—", Palette.cyan)
                metric("Modo", model.status?.operatingMode.rawValue ?? "—", model.status?.operatingMode == .active ? Palette.magenta : Palette.amber)
            }
            HStack(spacing: 12) {
                metric("CPU", cpuValue, loadColor(model.status?.resources?.cpuPercent), detail: "uso do servidor")
                metric("Memória", memoryValue, loadColor(model.status?.resources?.memoryPercent), detail: memoryDetail)
            }
        }
    }

    private var cpuValue: String {
        guard let cpu = model.status?.resources?.cpuPercent else { return "—" }
        return String(format: "%.1f%%", cpu)
    }

    private var memoryValue: String {
        guard let memory = model.status?.resources?.memoryPercent else { return "—" }
        return String(format: "%.1f%%", memory)
    }

    private var memoryDetail: String {
        guard let resources = model.status?.resources else { return "aguardando leitura" }
        return "\(Self.gigabytes(resources.memoryUsedBytes)) / \(Self.gigabytes(resources.memoryTotalBytes))"
    }

    private func loadColor(_ percent: Double?) -> Color {
        guard let percent else { return Palette.cyan }
        if percent >= 90 { return Palette.magenta }
        if percent >= 75 { return Palette.amber }
        return Palette.cyan
    }

    private static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }

    private func metric(_ title: String, _ value: String, _ color: Color, detail: String? = nil) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(.title2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(color)
                if let detail {
                    Text(detail)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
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
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(model.status?.geoDatabaseLoaded == true ? "Mapa-múndi · GeoIP local" : "Mapa-múndi · GeoIP aguardando GeoLite2")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Palette.ink)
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
