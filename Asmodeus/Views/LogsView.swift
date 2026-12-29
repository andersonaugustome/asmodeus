import SharedModels
import SwiftUI

private enum LogStatusFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case notFound = "404"
    case forbidden = "403"
    var id: String { rawValue }

    var status: Int? {
        switch self {
        case .all: nil
        case .notFound: 404
        case .forbidden: 403
        }
    }
}

struct LogsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var source: ApacheLogSource = .access
    @State private var query = ""
    @State private var statusFilter: LogStatusFilter = .all
    @State private var page = ApacheLogPage.unavailable(source: .access, path: "", detail: "", exists: false)
    @State private var stats = ApacheLogStats.unavailable(path: "", rangeSeconds: 86_400, detail: "", exists: false)
    @State private var loading = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statsRow
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    filters
                    if model.tunnelState != .connected {
                        emptyState("Conecte um servidor para ler o access.log e o error.log do Apache.")
                    } else if !page.readable && !page.detail.isEmpty {
                        emptyState(page.detail)
                    } else if page.entries.isEmpty {
                        emptyState(emptyMessage)
                    } else {
                        logTable
                    }
                    footer
                }
            }
        }
        .task(id: refreshToken) {
            await reload()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
        .onChange(of: query) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    private var refreshToken: String {
        "\(source.rawValue)|\(statusFilter.rawValue)|\(model.tunnelState.label)"
    }

    private var statsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            statCard(title: "404", value: "\(stats.status404)", tint: Palette.amber, subtitle: "no access.log das últimas 24 h")
            statCard(title: "403", value: "\(stats.status403)", tint: Palette.magenta, subtitle: "no access.log das últimas 24 h")
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ROTAS 404")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.amber)
                    ranking(stats.top404Paths.map { ($0.path, $0.count) }, empty: "Nenhuma rota 404.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("IPS 404 / 403")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.magenta)
                    ipRanking
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var header: some View {
        HStack {
            Text("LOGS APACHE")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Palette.cyan)
            Spacer()
            Text(page.path.isEmpty ? source.fileLabel : page.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("Atualizar") {
                Task { await reload() }
            }
            .disabled(loading || model.tunnelState != .connected)
        }
    }

    private var filters: some View {
        HStack {
            Picker("Arquivo", selection: $source) {
                Text("Access").tag(ApacheLogSource.access)
                Text("Error").tag(ApacheLogSource.error)
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
            Picker("Status", selection: $statusFilter) {
                ForEach(LogStatusFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 200)
            TextField("Buscar IP, rota, status, User-Agent ou texto", text: $query)
        }
    }

    private var logTable: some View {
        Table(page.entries) {
            TableColumn("Hora") { entry in
                Text(timeLabel(entry.timestamp))
                    .font(.system(.caption, design: .monospaced))
            }
            .width(90)
            TableColumn("IP") { entry in
                Text(entry.ip ?? "—")
                    .font(.system(.body, design: .monospaced))
            }
            .width(min: 110, ideal: 140)
            TableColumn("HTTP") { entry in
                Text(httpLabel(entry))
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(statusColor(entry.status))
            }
            .width(70)
            TableColumn(source == .access ? "Rota" : "Mensagem") { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(routeLabel(entry))
                        .lineLimit(1)
                    if source == .access, !entry.userAgent.isEmpty {
                        Text(entry.userAgent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            TableColumn("Ações") { entry in
                if let ip = entry.ip {
                    HStack {
                        if isBanned(ip) {
                            Text("Banido")
                                .font(.caption)
                                .foregroundStyle(Palette.magenta)
                        }
                        Button("Banir") {
                            Task { await model.ban(ip: ip, permanent: true, reason: "Banido a partir dos logs do Apache") }
                        }
                    }
                    .buttonStyle(.borderless)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
            .width(min: 110, ideal: 140)
        }
    }

    private var footer: some View {
        HStack {
            Text(footerLabel)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer()
            if loading {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var ipRanking: some View {
        let rows = uniqueIPRows
        if rows.isEmpty {
            return AnyView(Text("Nenhum IP com 404 ou 403.").font(.caption).foregroundStyle(.secondary))
        }
        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                ForEach(rows) { row in
                    HStack {
                        Text("\(row.status)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(row.status == 403 ? Palette.magenta : Palette.amber)
                            .frame(width: 28, alignment: .leading)
                        Text(row.ip)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Text("\(row.count)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button("Banir") {
                            Task { await model.ban(ip: row.ip, permanent: true, reason: "Banido a partir das estatísticas \(row.status)") }
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
            }
        )
    }

    private var uniqueIPRows: [LogIPCount] {
        Array((stats.top404IPs + stats.top403IPs).prefix(8))
    }

    private var emptyMessage: String {
        if !query.isEmpty || statusFilter != .all {
            return "Nenhuma linha corresponde à busca."
        }
        return "Nenhuma linha recente em \(source.fileLabel)."
    }

    private var footerLabel: String {
        var parts = ["\(page.entries.count) linhas"]
        if page.hasMore { parts.append("há mais resultados") }
        if page.truncated || stats.truncated { parts.append("arquivo grande, leitura pelo final") }
        if stats.readable { parts.append("\(stats.total) acessos em 24 h") }
        if !stats.detail.isEmpty { parts.append(stats.detail) }
        else if !page.detail.isEmpty { parts.append(page.detail) }
        return parts.joined(separator: " · ")
    }

    private func statCard(title: String, value: String, tint: Color, subtitle: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(tint)
                Text(value)
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 150, alignment: .leading)
        }
    }

    private func ranking(_ rows: [(String, Int)], empty: String) -> some View {
        Group {
            if rows.isEmpty {
                Text(empty).font(.caption).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack {
                            Text(row.0).lineLimit(1)
                            Spacer()
                            Text("\(row.1)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func routeLabel(_ entry: ApacheLogEntry) -> String {
        if source == .error {
            return entry.message.isEmpty ? entry.raw : entry.message
        }
        if !entry.query.isEmpty {
            return "\(entry.path)?\(entry.query)"
        }
        return entry.path.isEmpty ? entry.raw : entry.path
    }

    private func httpLabel(_ entry: ApacheLogEntry) -> String {
        if let status = entry.status { return "\(status)" }
        if let level = entry.level, !level.isEmpty { return level }
        return "—"
    }

    private func statusColor(_ status: Int?) -> Color {
        switch status {
        case 403: Palette.magenta
        case 404: Palette.amber
        default: Palette.ink
        }
    }

    private func timeLabel(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .omitted, time: .standard)
    }

    private func isBanned(_ ip: String) -> Bool {
        model.bans.contains { $0.ip == ip && $0.active }
    }

    private func reload() async {
        guard model.tunnelState == .connected else { return }
        loading = true
        defer { loading = false }
        if let loaded = await model.loadApacheLogs(source: source, query: query, status: statusFilter.status) {
            page = loaded.0
            stats = loaded.1
        }
    }
}
