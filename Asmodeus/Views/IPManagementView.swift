import SwiftUI

struct IPManagementView: View {
    @EnvironmentObject private var model: AppModel
    @State private var cidr = ""
    @State private var note = ""
    @State private var banIP = ""

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("IPS BANIDOS")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.magenta)
                    HStack {
                        TextField("IP para banir", text: $banIP)
                        Button("Ban permanente") {
                            Task { await model.ban(ip: banIP, permanent: true) }
                        }
                    }
                    List(model.bans) { ban in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(ban.ip).font(.system(.body, design: .monospaced))
                                Text(ban.reason).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let remaining = ban.remainingSeconds {
                                Text("\(remaining)s")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(Palette.amber)
                            } else {
                                Text("permanente").font(.caption).foregroundStyle(Palette.magenta)
                            }
                            Button("Desbanir") {
                                Task { await model.unban(ban) }
                            }
                        }
                    }
                }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("WHITELIST")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Palette.cyan)
                    HStack {
                        TextField("IP ou CIDR", text: $cidr)
                        TextField("Nota", text: $note)
                        Button("Adicionar") {
                            Task {
                                await model.addWhitelist(cidr: cidr, note: note)
                                cidr = ""
                                note = ""
                            }
                        }
                    }
                    List(model.whitelist) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.cidr).font(.system(.body, design: .monospaced))
                                Text(entry.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if entry.system {
                                Text("sistema").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button("Remover") {
                                    Task { await model.removeWhitelist(entry) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
