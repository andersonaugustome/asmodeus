import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $model.sidebar) { item in
                Label(item.rawValue, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                connectionFooter
                    .padding(12)
            }
        } detail: {
            ZStack {
                Palette.paper.ignoresSafeArea()
                detail
                    .padding(18)
            }
        }
        .background(WindowGlassBackground())
    }

    @ViewBuilder
    private var detail: some View {
        switch model.sidebar {
        case .dashboard: DashboardView()
        case .feed: LiveFeedView()
        case .logs: LogsView()
        case .addresses: IPManagementView()
        case .rules: RulesEditorView()
        case .signatures: SignaturesView()
        case .servers: ServersView()
        }
    }

    private var connectionFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatusPill(title: "SSH \(model.tunnelState.label)", color: tunnelColor)
            StatusPill(
                title: model.status?.health.rawValue ?? "agente offline",
                color: model.status == nil ? Palette.amber : Palette.cyan
            )
            HStack {
                Button(model.tunnelState == .connected ? "Desconectar" : "Conectar") {
                    if model.tunnelState == .connected {
                        model.disconnect()
                    } else {
                        model.connectSelected()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.ink)
            }
            if let error = model.lastError ?? model.tunnelState.detail {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(Palette.magenta)
                    .lineLimit(4)
            }
        }
    }

    private var tunnelColor: Color {
        switch model.tunnelState {
        case .connected: Palette.cyan
        case .connecting, .reconnecting: Palette.amber
        case .disconnected, .failed: Palette.magenta
        }
    }
}

struct MenuBarStatusView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.selectedServer?.name ?? "Nenhum servidor")
                .font(.headline)
            Text("SSH \(model.tunnelState.label)")
            Text("Bloqueios hoje: \(model.status?.blockedToday ?? 0)")
                .font(.system(.body, design: .monospaced))
            Text(resourceLine)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            Button(model.tunnelState == .connected ? "Desconectar" : "Conectar") {
                if model.tunnelState == .connected {
                    model.disconnect()
                } else {
                    model.connectSelected()
                }
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private var resourceLine: String {
        guard let resources = model.status?.resources else { return "CPU — · Memória —" }
        return String(format: "CPU %.1f%% · Memória %.1f%%", resources.cpuPercent, resources.memoryPercent)
    }
}
