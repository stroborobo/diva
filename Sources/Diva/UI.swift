// Menu bar item and settings window: plain text, no styling effort.
import AppKit
import Combine
import DivaCore
import FluidAudio
import SwiftUI

/// The menu's top lines, only while they hold (short forms of the settings lines).
func menuLines(_ s: AppState) -> [String] {
    var lines: [String] = []
    switch s.model {
    case .missing: lines.append("Modell fehlt")
    case .loading: lines.append("Modell lädt …")
    case .failed: lines.append("Modell konnte nicht geladen werden")
    case .ready: break
    }
    if s.microphone != .granted { lines.append("Mikrofon nicht freigegeben") }
    if !s.accessibility { lines.append("Bedienungshilfen nicht freigegeben") }
    if !s.inputSourceReady { lines.append("Eingabequelle fehlt") }
    return lines
}

@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let controller: Controller

    init(controller: Controller) {
        self.controller = controller
        super.init()
        item.button?.image = NSImage(systemSymbolName: "mic", accessibilityDescription: "Diva")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let lines = menuLines(controller.state)
        for line in lines { menu.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false }
        if !lines.isEmpty { menu.addItem(.separator()) }
        let settings = menu.addItem(withTitle: "Einstellungen …", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        let quit = menu.addItem(withTitle: "Beenden", action: #selector(quitDiva), keyEquivalent: "")
        quit.target = self
    }

    @objc private func openSettings() { controller.showSettings() }
    @objc private func quitDiva() { controller.send(.quit) }
}

struct SettingsView: View {
    @ObservedObject var controller: Controller
    @State private var selected: String?

    private var s: AppState { controller.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Modell", modelText) {
                switch s.model {
                case .missing: Button("Herunterladen") { controller.send(.downloadModel) }
                case .failed: Button("Erneut versuchen") { controller.send(.retryModel) }
                default: EmptyView()
                }
            }
            row("Mikrofon", s.microphone == .granted ? "freigegeben" : "nicht freigegeben") {
                if s.microphone != .granted { Button("Freigeben") { controller.send(.requestMicrophone) } }
            }
            row("Bedienungshilfen", (s.accessibility ? "freigegeben" : "nicht freigegeben") + " (nur für Tasten vorher und nachher nötig)") {
                if !s.accessibility { Button("Systemeinstellungen öffnen") { controller.send(.openAccessibilitySettings) } }
            }
            row("Eingabequelle", s.inputSourceReady ? "bereit"
                : "fehlt: unter Tastatur → Texteingabe → Eingabequellen „Diva“ hinzufügen"
                + (s.inputSourceFailure.map { " (\($0))" } ?? "")) {
                if !s.inputSourceReady { Button("Tastatur-Einstellungen öffnen") { controller.send(.openInputSourceSettings) } }
            }
            Divider()
            if let error = controller.profilesError {
                Text("Profile nicht lesbar, nichts wird gespeichert: \(error)").foregroundStyle(.red)
            }
            List(s.profiles, id: \.bundleID, selection: $selected) { p in
                HStack {
                    Text(p.name).frame(width: 160, alignment: .leading)
                    keyMenu("Taste vorher", bind(p, \.keyBeforeStart))
                    keyMenu("Taste nachher", bind(p, \.keyAfterCommit))
                    Picker("Fensterwechsel", selection: reactivation(p)) {
                        Text("nie").tag(Reactivation.never)
                        Text("wenn kein Feld").tag(Reactivation.whenNoField)
                        Text("immer").tag(Reactivation.always)
                    }.frame(width: 220)
                    Picker("", selection: language(p)) {
                        Text("automatisch").tag("")
                        ForEach(Language.allCases, id: \.rawValue) {
                            Text(Locale(identifier: "de").localizedString(forLanguageCode: $0.rawValue) ?? $0.rawValue)
                                .tag($0.rawValue)
                        }
                    }.frame(width: 140)
                }.tag(p.bundleID)
            }.frame(minHeight: 140)
            HStack {
                Menu("+") {
                    let apps = controller.runningAppsForProfile()
                    if apps.isEmpty { Text("Keine weiteren Apps offen") }
                    ForEach(apps, id: \.bundleID) { app in
                        Button(app.name) { controller.send(.addProfile(bundleID: app.bundleID, name: app.name)) }
                    }
                }.frame(width: 50).disabled(controller.profilesError != nil)
                Button("–") {
                    if let selected { controller.send(.removeProfile(bundleID: selected)) }
                }.disabled(selected == nil)
            }
        }
        .padding(16)
        .frame(minWidth: 640)
    }

    private var modelText: String {
        switch s.model {
        case .missing: "fehlt"
        case .loading: "lädt …"
        case .ready: "bereit"
        case let .failed(reason): "konnte nicht geladen werden: \(reason)"
        }
    }

    private func row<B: View>(_ title: String, _ text: String, @ViewBuilder button: () -> B) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Text(text)
            Spacer()
            button()
        }
    }

    private func keyMenu(_ title: String, _ selection: Binding<ProfileKey>) -> some View {
        Picker(title, selection: selection) {
            ForEach(ProfileKey.allCases, id: \.self) { Text($0.label).tag($0) }
        }.frame(width: 190)
    }

    private func bind(_ p: Profile, _ key: WritableKeyPath<Profile, ProfileKey>) -> Binding<ProfileKey> {
        Binding(get: { p[keyPath: key] }, set: { value in
            var q = p; q[keyPath: key] = value
            controller.send(.changeProfile(bundleID: p.bundleID, keyBeforeStart: q.keyBeforeStart,
                                           keyAfterCommit: q.keyAfterCommit,
                                           reactivateAfterSwitch: q.reactivateAfterSwitch, language: q.language))
        })
    }

    private func reactivation(_ p: Profile) -> Binding<Reactivation> {
        Binding(get: { p.reactivateAfterSwitch }, set: { value in
            controller.send(.changeProfile(bundleID: p.bundleID, keyBeforeStart: p.keyBeforeStart,
                                           keyAfterCommit: p.keyAfterCommit,
                                           reactivateAfterSwitch: value, language: p.language))
        })
    }

    private func language(_ p: Profile) -> Binding<String> {
        Binding(get: { p.language ?? "" }, set: { value in
            controller.send(.changeProfile(bundleID: p.bundleID, keyBeforeStart: p.keyBeforeStart,
                                           keyAfterCommit: p.keyAfterCommit,
                                           reactivateAfterSwitch: p.reactivateAfterSwitch,
                                           language: value.isEmpty ? nil : value))
        })
    }
}

extension ProfileKey {
    /// As the Settings menus show it.
    var label: String {
        switch self {
        case .none: "keine"
        case .return: "Return"
        case .escape: "Esc"
        default: rawValue.uppercased()
        }
    }
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let controller: Controller
    private var levelWatch: AnyCancellable?

    init(controller: Controller) { self.controller = controller }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(controller: controller)))
            w.title = "Diva"
            w.styleMask = [.titled, .closable, .resizable]
            w.delegate = self
            w.isReleasedWhenClosed = false
            window = w
            // While something is missing, the window stays above other apps'
            // windows, so it is still there after a trip to System Settings.
            levelWatch = controller.$state.sink { [weak w] state in
                w?.level = menuLines(state).isEmpty ? .normal : .floating
            }
        }
        // A menu bar app is not active when its menu is used; without this the
        // window can open behind the frontmost app.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowDidBecomeKey(_ notification: Notification) { controller.recheck() }
}
