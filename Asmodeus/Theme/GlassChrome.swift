import AppKit
import SharedModels
import SwiftUI

enum Palette {
    static let cyan = Color(red: 0.35, green: 0.92, blue: 0.95)
    static let amber = Color(red: 0.98, green: 0.74, blue: 0.28)
    static let magenta = Color(red: 0.98, green: 0.28, blue: 0.48)
    static let ink = Color(red: 0.04, green: 0.06, blue: 0.10)
}

struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background { glassBackground }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Palette.cyan.opacity(0.45), Color.white.opacity(0.08), Palette.magenta.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
    }

    @ViewBuilder
    private var glassBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if #available(macOS 26.0, *) {
            shape
                .fill(Color.white.opacity(0.02))
                .glassEffect(.regular.tint(Palette.cyan.opacity(0.08)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }
}

struct StatusPill: View {
    var title: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.system(.caption, design: .monospaced))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }
}

extension EventKind {
    var tint: Color {
        switch self {
        case .access: Palette.cyan
        case .suspicious: Palette.amber
        case .attack, .blocked: Palette.magenta
        }
    }
}

func flagEmoji(for countryCode: String?) -> String {
    guard let countryCode, countryCode.count == 2 else { return "🏳️" }
    let base: UInt32 = 127397
    var result = ""
    for scalar in countryCode.uppercased().unicodeScalars {
        guard let flag = UnicodeScalar(base + scalar.value) else { return "🏳️" }
        result.unicodeScalars.append(flag)
    }
    return result
}
