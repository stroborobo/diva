// The macOS edge: hotkey, key presses, permissions, input sources, IPC.
import AVFoundation
import ApplicationServices
import Carbon
import Cocoa
import DivaCore

// MARK: hotkey

/// Carbon's RegisterEventHotKey needs no permission and fires for events
/// posted by other processes (Telekin) as well; see probe/hotkey-synthetic.
final class Hotkey {
    private var ref: EventHotKeyRef?
    private static var handler: (@MainActor () -> Void)?

    /// ⇧F12 (spec: fixed).
    func register(_ onPress: @escaping @MainActor () -> Void) -> Bool {
        Hotkey.handler = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Hotkey.handler?() }
            return noErr
        }, 1, &spec, nil, nil)
        let status = RegisterEventHotKey(UInt32(kVK_F12), UInt32(shiftKey),
                                         EventHotKeyID(signature: 0x44495641, id: 1),
                                         GetApplicationEventTarget(), 0, &ref)
        return status == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

// MARK: keys and permissions

enum Keys {
    /// Needs Accessibility; the rules check that before.
    static func pressReturn() {
        for down in [true, false] {
            CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                    virtualKey: CGKeyCode(kVK_Return), keyDown: down)?.post(tap: .cghidEventTap)
        }
    }
}

enum Permissions {
    static func microphone() -> MicrophoneState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .undecided
        default: .missing
        }
    }

    static func accessibility() -> Bool { AXIsProcessTrusted() }

    static func requestMicrophone() async -> MicrophoneState {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        return microphone()
    }

    static func open(_ pane: SettingsPane) {
        if pane == .keyboard {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
            return
        }
        let anchor = pane == .microphone ? "Privacy_Microphone" : "Privacy_Accessibility"
        if pane == .accessibility {
            // Also adds Diva to the list in System Settings.
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): false] as CFDictionary)
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }
}

// MARK: input source

enum InputSource {
    private static func property(_ s: TISInputSource, _ key: CFString) -> Any? {
        guard let p = TISGetInputSourceProperty(s, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
    }

    static func id(of s: TISInputSource) -> String { property(s, kTISPropertyInputSourceID) as? String ?? "" }

    static func current() -> String { id(of: TISCopyCurrentKeyboardInputSource().takeRetainedValue()) }

    private static func list(_ filter: [CFString: Any]) -> [TISInputSource] {
        (TISCreateInputSourceList(filter as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
    }

    static func diva() -> TISInputSource? { list([kTISPropertyBundleID: Wire.imeBundleID]).first }

    static func select(_ sourceID: String) {
        if let s = list([kTISPropertyInputSourceID: sourceID]).first { TISSelectInputSource(s) }
    }

    static func selectDiva() {
        if let s = diva() { TISSelectInputSource(s) }
    }

    private static var imeInside: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/DivaIME.app") }
    private static var imeInstalled: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods/DivaIME.app")
    }

    private static func version(_ url: URL) -> Int {
        Int((Bundle(url: url)?.infoDictionary?["CFBundleVersion"] as? String) ?? "") ?? 0
    }

    /// Copies the bundled input method to where macOS loads it from when it
    /// is missing or older, registers and enables it. Returns the state the
    /// rules call input_source_ready, and why not.
    static func ensureReady() -> (ready: Bool, failure: String?) {
        let fm = FileManager.default
        do {
            if !fm.fileExists(atPath: imeInstalled.path) || version(imeInstalled) < version(imeInside) {
                guard fm.fileExists(atPath: imeInside.path) else { return (false, "DivaIME.app fehlt im Bundle") }
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: Wire.imeBundleID) {
                    app.terminate()
                }
                try fm.createDirectory(at: imeInstalled.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: imeInstalled.path) { try fm.removeItem(at: imeInstalled) }
                try fm.copyItem(at: imeInside, to: imeInstalled)
                let status = TISRegisterInputSource(imeInstalled as CFURL)
                guard status == noErr else { return (false, "TISRegisterInputSource: \(status)") }
            }
        } catch {
            return (false, error.localizedDescription)
        }
        guard let source = diva() else { return (false, "macOS kennt die Eingabequelle nicht") }
        // TISEnableInputSource answers noErr for a third-party input method
        // but changes nothing (macOS 27.2, probe/tis-enable); it is tried
        // anyway, and enabled-ness is read from the list of enabled sources.
        func enabled() -> Bool {
            !((TISCreateInputSourceList([kTISPropertyBundleID: Wire.imeBundleID] as CFDictionary, false)?
                .takeRetainedValue() as? [TISInputSource]) ?? []).isEmpty
        }
        if !enabled() { TISEnableInputSource(source) }
        return enabled() ? (true, nil)
            : (false, "„Diva“ fehlt unter Tastatur → Texteingabe → Eingabequellen")
    }
}

// MARK: IPC

/// App side of the two local ports. Sends are blocking calls with a timeout,
/// so they run off the main thread.
final class IMEPort: @unchecked Sendable {
    private let queue = DispatchQueue(label: "diva.ime.port")
    private var port: CFMessagePort? // must stay alive: a released port is invalidated
    nonisolated(unsafe) private static var onFocusLost: (@MainActor () -> Void)?

    func listen(onFocusLost: @escaping @MainActor () -> Void) {
        IMEPort.onFocusLost = onFocusLost
        let callback: CFMessagePortCallBack = { _, msgid, _, _ in
            if Wire.ToApp(rawValue: msgid) == .focusLost {
                DispatchQueue.main.async { MainActor.assumeIsolated { IMEPort.onFocusLost?() } }
            }
            return nil
        }
        port = CFMessagePortCreateLocal(nil, Wire.appPort as CFString, callback, nil, nil)
        if let port { CFMessagePortSetDispatchQueue(port, .main) }
    }

    @discardableResult
    func send(_ command: Wire.ToIME, _ text: String = "") async -> String? {
        await withCheckedContinuation { cont in
            queue.async {
                guard let port = CFMessagePortCreateRemote(nil, Wire.imePort as CFString) else {
                    return cont.resume(returning: nil)
                }
                var reply: Unmanaged<CFData>?
                let status = CFMessagePortSendRequest(port, command.rawValue, Wire.data(text) as CFData,
                                                      1.0, 1.0, CFRunLoopMode.defaultMode.rawValue, &reply)
                guard status == kCFMessagePortSuccess, let reply else { return cont.resume(returning: nil) }
                cont.resume(returning: String(data: reply.takeRetainedValue() as Data, encoding: .utf8))
            }
        }
    }
}
