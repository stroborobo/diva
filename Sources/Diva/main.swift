// Diva: menu bar app. Owns the model, the microphone, the hotkey, the
// settings and the warnings; the input method only writes into the field.
import AppKit

@MainActor
func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = Controller()
    let menu = MenuBar(controller: controller)
    let settings = SettingsWindow(controller: controller)
    controller.showSettings = { settings.show() }
    controller.start()
    withExtendedLifetime((menu, settings, controller)) { app.run() }
}
MainActor.assumeIsolated { main() }
