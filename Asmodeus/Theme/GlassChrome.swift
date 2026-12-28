import AppKit
import SharedModels
import SwiftUI

enum Palette {
    static let cyan = adaptive(
        light: NSColor(calibratedWhite: 0.08, alpha: 1),
        dark: NSColor(calibratedWhite: 0.92, alpha: 1)
    )
    static let amber = adaptive(
        light: NSColor(calibratedRed: 0.45, green: 0.32, blue: 0.08, alpha: 1),
        dark: NSColor(calibratedRed: 0.93, green: 0.74, blue: 0.36, alpha: 1)
    )
    static let magenta = adaptive(
        light: NSColor(calibratedRed: 0.72, green: 0.12, blue: 0.16, alpha: 1),
        dark: NSColor(calibratedRed: 0.96, green: 0.42, blue: 0.45, alpha: 1)
    )
    static let ink = adaptive(
        light: NSColor(calibratedWhite: 0.08, alpha: 1),
        dark: NSColor(calibratedWhite: 0.94, alpha: 1)
    )
    static let paper = adaptive(
        light: NSColor(calibratedRed: 0.975, green: 0.975, blue: 0.97, alpha: 1),
        dark: NSColor(calibratedWhite: 0.11, alpha: 1)
    )
    static let card = adaptive(
        light: NSColor.white,
        dark: NSColor(calibratedWhite: 0.16, alpha: 1)
    )
    static let line = adaptive(
        light: NSColor(calibratedRed: 0.86, green: 0.86, blue: 0.84, alpha: 1),
        dark: NSColor(calibratedWhite: 0.28, alpha: 1)
    )

    static let paperNS = dynamic(
        light: NSColor(calibratedRed: 0.975, green: 0.975, blue: 0.97, alpha: 1),
        dark: NSColor(calibratedWhite: 0.11, alpha: 1)
    )
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: dynamic(light: light, dark: dark))
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

final class AppearanceBackgroundView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyBackground()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
    }

    func applyBackground() {
        wantsLayer = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Palette.paperNS.cgColor
        }
    }
}

struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        AppearanceBackgroundView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? AppearanceBackgroundView)?.applyBackground()
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
