import SwiftUI

@main
struct AsmodeusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Asmodeus") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 760)
                .background(WindowGlassBackground())
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1380, height: 880)

        MenuBarExtra {
            MenuBarStatusView()
                .environmentObject(model)
        } label: {
            Image("MenuBarIcon")
                .renderingMode(.original)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
                .accessibilityLabel(model.tunnelState == .connected ? "Asmodeus conectado" : "Asmodeus")
        }
        .menuBarExtraStyle(.window)
    }
}
