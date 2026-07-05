import SwiftUI
import AppKit

@main
struct MacEQApp: App {
    @StateObject private var controller = EQController()

    init() {
        // Needed when running as a bare SPM executable so the window shows
        // and the app appears in the Dock.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    var body: some Scene {
        WindowGroup("MacEQ") {
            ContentView()
                .environmentObject(controller)
                .onAppear { controller.start() }
                .onDisappear { controller.stop() }
        }
        .windowResizability(.contentSize)
    }
}
