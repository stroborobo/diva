// Diva: menu bar app. Owns the model, the microphone, the hotkey, the
// settings and the warnings; the input method only writes into the field.
import AppKit

/// A termination request from macOS (logout, Quit from the Dock or Activity
/// Monitor) goes the way of Quit: a running dictation is committed first.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller: Controller
    init(controller: Controller) { self.controller = controller }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard controller.state.dictation != nil else { return .terminateNow }
        controller.send(.quit)
        return .terminateCancel
    }
}

@MainActor
func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = Controller()
    let delegate = AppDelegate(controller: controller)
    app.delegate = delegate
    let menu = MenuBar(controller: controller)
    let settings = SettingsWindow(controller: controller)
    controller.showSettings = { settings.show() }
    controller.start()
    withExtendedLifetime((menu, settings, controller, delegate)) { app.run() }
}
MainActor.assumeIsolated { main() }
