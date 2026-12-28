import SharedModels
import SwiftUI

struct LiveFeedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("LIVE FEED")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Palette.cyan)
                Table(model.events) {
                    TableColumn("Hora") { event in
                        Text(event.timestamp.formatted(date: .omitted, time: .standard))
                            .font(.system(.caption, design: .monospaced))
                    }
                    .width(80)
                    TableColumn("Origem") { event in
                        Text("\(flagEmoji(for: event.geo?.countryCode)) \(event.geo?.countryCode ?? "--")")
                    }
                    .width(70)
                    TableColumn("IP") { event in
                        Text(event.ip).font(.system(.body, design: .monospaced))
                    }
                    TableColumn("Rota") { event in
                        Text(event.path).lineLimit(1)
                    }
                    TableColumn("Regra") { event in
                        Text(event.signatureID ?? event.ruleID ?? "—")
                            .foregroundStyle(event.kind.tint)
                    }
                    TableColumn("HTTP") { event in
                        Text("\(event.status)")
                            .font(.system(.body, design: .monospaced))
                    }
                    .width(50)
                    TableColumn("Ações") { event in
                        HStack {
                            Button("Banir") { Task { await model.ban(ip: event.ip, permanent: true) } }
                            Button("Whitelist") { Task { await model.addWhitelist(cidr: event.ip, note: "Live feed") } }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}
