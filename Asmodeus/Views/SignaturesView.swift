import SharedModels
import SwiftUI

struct SignaturesView: View {
    @EnvironmentObject private var model: AppModel

    var filtered: [Signature] {
        guard !model.signatureQuery.isEmpty else { return model.signatures }
        return model.signatures.filter {
            $0.id.localizedCaseInsensitiveContains(model.signatureQuery)
                || $0.pattern.localizedCaseInsensitiveContains(model.signatureQuery)
                || $0.description.localizedCaseInsensitiveContains(model.signatureQuery)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("FEED GIT")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.cyan)
                    HStack {
                        TextField("URL do repositório", text: $model.feedURL)
                        TextField("Branch", text: $model.feedBranch)
                            .frame(width: 120)
                        Button("Salvar feed") { Task { await model.saveFeedConfiguration() } }
                        Button("Atualizar do Git") { Task { await model.syncFeed() } }
                    }
                    Text("Commit \(model.status?.feed.lastCommit ?? "—") · \(model.status?.feed.feedVersion ?? "sem versão") · \(model.status?.feed.state.rawValue ?? "idle")")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let error = model.status?.feed.lastError {
                        Text(error).foregroundStyle(Palette.magenta).font(.caption)
                    }
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TESTE LOCAL")
                        .font(.system(.caption, design: .monospaced))
                    HStack {
                        TextField("URL ou rota", text: $model.testTarget)
                        TextField("User-Agent", text: $model.testUserAgent)
                        Button("Testar") { Task { await model.runSignatureTest() } }
                    }
                    if let result = model.testResult {
                        if result.matches.isEmpty {
                            Text("Nenhuma assinatura disparou.").foregroundStyle(Palette.cyan)
                        } else {
                            ForEach(result.matches) { match in
                                Text("\(match.signatureID) · \(match.description)")
                                    .foregroundStyle(Palette.amber)
                            }
                        }
                    }
                }
            }
            GlassCard {
                VStack(alignment: .leading) {
                    TextField("Pesquisar assinaturas", text: $model.signatureQuery)
                    List(filtered) { signature in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(signature.id).font(.system(.body, design: .monospaced))
                                Text("\(signature.matchType.rawValue) · \(signature.pattern)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(signature.description).font(.caption)
                            }
                            Spacer()
                            Text(signature.source.rawValue).font(.caption)
                            Button(signature.enabled ? "Desativar" : "Ativar") {
                                Task { await model.toggleSignature(signature) }
                            }
                        }
                    }
                }
            }
        }
    }
}
