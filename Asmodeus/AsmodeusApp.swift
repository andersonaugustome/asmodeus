import SwiftUI

@main
struct AsmodeusApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Asmodeus") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 760)
                .background(WindowGlassBackground())
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1380, height: 880)

        MenuBarExtra("Asmodeus", systemImage: model.tunnelState == .connected ? "shield.lefthalf.filled" : "shield") {
            MenuBarStatusView()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}
