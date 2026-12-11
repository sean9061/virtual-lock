import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct VirtualLockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        SettingsKey.registerDefaults()
    }

    var body: some Scene {
        Window("VirtualLock", id: "main") {
            ContentView()
                .environmentObject(GuardController.shared)
        }
        .windowResizability(.contentSize)
    }
}
