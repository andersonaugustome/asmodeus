import AppKit

@MainActor
final class AppearanceIconController {
    static let shared = AppearanceIconController()

    private var observer: NSObjectProtocol?

    func start() {
        apply()
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default.addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.apply()
            }
        }
    }

    private func apply() {
        let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        let name = match == .darkAqua ? "AppIconDark" : "AppIconLight"
        guard let image = NSImage(named: name) else { return }
        NSApp.applicationIconImage = image
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppearanceIconController.shared.start()
    }
}
