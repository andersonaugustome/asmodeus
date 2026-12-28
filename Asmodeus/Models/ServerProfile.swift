import Foundation

struct ServerProfile: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var host: String
    var sshPort: Int
    var username: String
    var privateKeyPath: String
    var remoteAgentPort: Int

    init(
        id: UUID = UUID(),
        name: String,
        host: String,
        sshPort: Int = 22,
        username: String,
        privateKeyPath: String,
        remoteAgentPort: Int = 8787
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.sshPort = sshPort
        self.username = username
        self.privateKeyPath = privateKeyPath
        self.remoteAgentPort = remoteAgentPort
    }
}

enum TunnelState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case failed(String)

    var label: String {
        switch self {
        case .disconnected: "Desconectado"
        case .connecting: "Conectando"
        case .connected: "Conectado"
        case .reconnecting: "Reconectando"
        case .failed: "Falha"
        }
    }
}

enum GlobeFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case attacks = "Ataques"
    case blocked = "Bloqueados"
    var id: String { rawValue }
}

enum TimeWindow: String, CaseIterable, Identifiable {
    case fiveMinutes = "5 min"
    case hour = "1 h"
    case day = "24 h"
    var id: String { rawValue }

    var seconds: TimeInterval {
        switch self {
        case .fiveMinutes: 300
        case .hour: 3_600
        case .day: 86_400
        }
    }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard = "Globo"
    case feed = "Live Feed"
    case addresses = "IPs"
    case rules = "Regras"
    case signatures = "Assinaturas"
    case servers = "Servidores"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dashboard: "globe.americas.fill"
        case .feed: "waveform.path.ecg"
        case .addresses: "lock.shield"
        case .rules: "slider.horizontal.3"
        case .signatures: "text.magnifyingglass"
        case .servers: "externaldrive.connected.to.line.below"
        }
    }
}
