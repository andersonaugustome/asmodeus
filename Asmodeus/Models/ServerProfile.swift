import Foundation

enum SSHAuthMethod: String, Codable, CaseIterable, Identifiable, Hashable {
    case key
    case password

    var id: String { rawValue }

    var label: String {
        switch self {
        case .key: "Chave SSH"
        case .password: "Senha SSH"
        }
    }
}

struct ServerProfile: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var host: String
    var sshPort: Int
    var username: String
    var authMethod: SSHAuthMethod
    var privateKeyPath: String
    var remoteAgentPort: Int

    init(
        id: UUID = UUID(),
        name: String,
        host: String,
        sshPort: Int = 22,
        username: String,
        authMethod: SSHAuthMethod = .key,
        privateKeyPath: String,
        remoteAgentPort: Int = 8787
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.sshPort = sshPort
        self.username = username
        self.authMethod = authMethod
        self.privateKeyPath = privateKeyPath
        self.remoteAgentPort = remoteAgentPort
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        host = try container.decode(String.self, forKey: .host)
        sshPort = try container.decode(Int.self, forKey: .sshPort)
        username = try container.decode(String.self, forKey: .username)
        authMethod = try container.decodeIfPresent(SSHAuthMethod.self, forKey: .authMethod) ?? .key
        privateKeyPath = try container.decodeIfPresent(String.self, forKey: .privateKeyPath) ?? ""
        remoteAgentPort = try container.decode(Int.self, forKey: .remoteAgentPort)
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

    var detail: String? {
        if case .failed(let message) = self {
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }
}

enum GlobeFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case attacks = "Ataques"
    case blocked = "Bloqueados"
    var id: String { rawValue }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard = "Globo"
    case feed = "Live Feed"
    case logs = "Logs"
    case addresses = "IPs"
    case rules = "Regras"
    case signatures = "Assinaturas"
    case servers = "Servidores"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dashboard: "globe.americas.fill"
        case .feed: "waveform.path.ecg"
        case .logs: "doc.text.magnifyingglass"
        case .addresses: "lock.shield"
        case .rules: "slider.horizontal.3"
        case .signatures: "text.magnifyingglass"
        case .servers: "externaldrive.connected.to.line.below"
        }
    }
}
