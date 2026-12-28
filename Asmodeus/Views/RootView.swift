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
                Palette.ink.opacity(0.35).ignoresSafeArea()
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
                .tint(Palette.cyan.opacity(0.8))
            }
            if let error = model.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(Palette.magenta)
                    .lineLimit(3)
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
}
