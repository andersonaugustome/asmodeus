import SwiftUI
import UniformTypeIdentifiers

struct ServersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var name = "capturame.com.br"
    @State private var host = "capturame.com.br"
    @State private var port = 22
    @State private var username = "fwpanel"
    @State private var keyPath = ""
    @State private var apiToken = ""
    @State private var passphrase = ""
    @State private var agentPort = 8787
    @State private var pickingKey = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SERVIDORES")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.cyan)
                    List(model.servers, selection: $model.selectedServerID) { server in
                        VStack(alignment: .leading) {
                            Text(server.name)
                            Text("\(server.username)@\(server.host):\(server.sshPort)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .tag(server.id)
                        .contextMenu {
                            Button("Remover", role: .destructive) { model.deleteServer(server) }
                        }
                    }
                }
            }
            GlassCard {
                Form {
                    TextField("Nome", text: $name)
                    TextField("Host", text: $host)
                    TextField("Porta SSH", value: $port, format: .number)
                    TextField("Usuário", text: $username)
                    HStack {
                        TextField("Chave privada", text: $keyPath)
                        Button("Escolher") { pickingKey = true }
                    }
                    SecureField("Passphrase da chave", text: $passphrase)
                    SecureField("Token da API do agente", text: $apiToken)
                    TextField("Porta do agente", value: $agentPort, format: .number)
                    Button("Salvar no Keychain e selecionar") {
                        let profile = ServerProfile(
                            name: name,
                            host: host,
                            sshPort: port,
                            username: username,
                            privateKeyPath: keyPath,
                            remoteAgentPort: agentPort
                        )
                        model.saveServer(profile, apiToken: apiToken, passphrase: passphrase)
                    }
                    Text("A API do agente permanece em 127.0.0.1 no servidor. O app só a alcança pelo túnel SSH local.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .formStyle(.grouped)
            }
        }
        .fileImporter(isPresented: $pickingKey, allowedContentTypes: [.data, .item]) { result in
            if case .success(let url) = result {
                keyPath = url.path
            }
        }
    }
}
