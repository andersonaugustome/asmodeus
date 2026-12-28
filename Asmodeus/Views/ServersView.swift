import SwiftUI
import UniformTypeIdentifiers

struct ServersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingID: UUID?
    @State private var name = "capturame.com.br"
    @State private var host = "capturame.com.br"
    @State private var port = 22
    @State private var username = "fwpanel"
    @State private var authMethod: SSHAuthMethod = .password
    @State private var keyPath = ""
    @State private var apiToken = ""
    @State private var passphrase = ""
    @State private var sshPassword = ""
    @State private var agentPort = 8787
    @State private var pickingKey = false
    @State private var formError: String?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("SERVIDORES")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Palette.cyan)
                        Spacer()
                        Button("Novo") { startNew() }
                    }
                    List(model.servers, selection: serverSelection) { server in
                        VStack(alignment: .leading) {
                            Text(server.name)
                            Text("\(server.username)@\(server.host):\(server.sshPort) · \(server.authMethod.label)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            model.selectedServerID = server.id
                            load(server)
                        }
                        .tag(server.id)
                        .contextMenu {
                            Button("Editar") {
                                model.selectedServerID = server.id
                                load(server)
                            }
                            Button("Remover", role: .destructive) { model.deleteServer(server) }
                        }
                    }
                }
            }
            GlassCard {
                Form {
                    Text(editingID == nil ? "Novo servidor" : "Editar servidor")
                        .font(.headline)
                    TextField("Nome", text: $name)
                    TextField("Host", text: $host)
                    TextField("Porta SSH", value: $port, format: .number.grouping(.never))
                    TextField("Usuário", text: $username)
                    Picker("Autenticação SSH", selection: $authMethod) {
                        ForEach(SSHAuthMethod.allCases) { method in
                            Text(method.label).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)
                    if authMethod == .key {
                        HStack {
                            TextField("Chave privada", text: $keyPath)
                            Button("Escolher") { pickingKey = true }
                        }
                        SecureField(editingID == nil ? "Passphrase da chave" : "Passphrase da chave (em branco mantém a atual)", text: $passphrase)
                    } else {
                        SecureField(editingID == nil ? "Senha SSH" : "Senha SSH (em branco mantém a atual)", text: $sshPassword)
                    }
                    SecureField(editingID == nil ? "Token da API do agente" : "Token da API (em branco mantém o atual)", text: $apiToken)
                    TextField("Porta do agente", value: $agentPort, format: .number.grouping(.never))
                    Button(editingID == nil ? "Salvar no Keychain e selecionar" : "Salvar alterações") {
                        save()
                    }
                    if let formError {
                        Text(formError)
                            .font(.caption)
                            .foregroundStyle(Palette.magenta)
                    }
                    Text("Selecione um servidor na lista para editar. A API continua em 127.0.0.1 e o painel só a alcança pelo túnel SSH.")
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
        .onAppear {
            if let server = model.selectedServer {
                load(server)
            }
        }
        .onChange(of: model.selectedServerID) { _, newID in
            guard let newID, let server = model.servers.first(where: { $0.id == newID }) else { return }
            load(server)
        }
        .onChange(of: model.servers) { _, servers in
            if let editingID, !servers.contains(where: { $0.id == editingID }) {
                if let server = model.selectedServer {
                    load(server)
                } else {
                    startNew()
                }
            }
        }
    }

    private var serverSelection: Binding<UUID?> {
        Binding(
            get: { model.selectedServerID },
            set: { newID in
                model.selectedServerID = newID
                if let newID, let server = model.servers.first(where: { $0.id == newID }) {
                    load(server)
                }
            }
        )
    }

    private func load(_ server: ServerProfile) {
        editingID = server.id
        name = server.name
        host = server.host
        port = server.sshPort
        username = server.username
        authMethod = server.authMethod
        keyPath = server.privateKeyPath
        agentPort = server.remoteAgentPort
        apiToken = ""
        passphrase = ""
        sshPassword = ""
        formError = nil
    }

    private func startNew() {
        editingID = nil
        name = "capturame.com.br"
        host = "capturame.com.br"
        port = 22
        username = "fwpanel"
        authMethod = .password
        keyPath = ""
        apiToken = ""
        passphrase = ""
        sshPassword = ""
        agentPort = 8787
        formError = nil
    }

    private func save() {
        formError = nil
        let tokenAccount = editingID.map { "token.\($0.uuidString)" }
        let hasStoredToken = tokenAccount.map { model.storedSecretExists(account: $0) } ?? false
        if apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasStoredToken {
            formError = "Informe o token da API do agente."
            return
        }
        if authMethod == .key && keyPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            formError = "Escolha a chave privada SSH."
            return
        }
        if authMethod == .password && sshPassword.isEmpty {
            let passwordAccount = editingID.map { "ssh.\($0.uuidString)" }
            let hasStoredPassword = passwordAccount.map { model.storedSecretExists(account: $0) } ?? false
            if !hasStoredPassword {
                formError = "Informe a senha SSH."
                return
            }
        }
        let profile = ServerProfile(
            id: editingID ?? UUID(),
            name: name,
            host: host,
            sshPort: port,
            username: username,
            authMethod: authMethod,
            privateKeyPath: authMethod == .key ? keyPath : "",
            remoteAgentPort: agentPort
        )
        model.saveServer(profile, apiToken: apiToken, keyPassphrase: passphrase, sshPassword: sshPassword)
        load(profile)
    }
}
