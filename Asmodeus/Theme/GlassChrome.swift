import AppKit
import SharedModels
import SwiftUI

enum Palette {
    static let cyan = Color(red: 0.08, green: 0.08, blue: 0.08)
    static let amber = Color(red: 0.45, green: 0.32, blue: 0.08)
    static let magenta = Color(red: 0.72, green: 0.12, blue: 0.16)
    static let ink = Color(red: 0.08, green: 0.08, blue: 0.08)
    static let paper = Color(red: 0.975, green: 0.975, blue: 0.97)
    static let line = Color(red: 0.86, green: 0.86, blue: 0.84)
}

struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(calibratedWhite: 0.975, alpha: 1).cgColor
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.line, lineWidth: 1)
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
        .background(color.opacity(0.08), in: Capsule())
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
