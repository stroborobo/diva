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

    /// ⇧F12 (spec: fixed). Returns nil when it is registered, else what failed.
    func register(_ onPress: @escaping @MainActor () -> Void) -> String? {
        Hotkey.handler = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Hotkey.handler?() }
            return noErr
        }, 1, &spec, nil, nil)
        guard installed == noErr else { return "InstallEventHandler: \(installed)" }
        let status = RegisterEventHotKey(UInt32(kVK_F12), UInt32(shiftKey),
                                         EventHotKeyID(signature: 0x44495641, id: 1),
                                         GetApplicationEventTarget(), 0, &ref)
        return status == noErr ? nil : "RegisterEventHotKey: \(status)"
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

// MARK: keys and permissions

enum Keys {
    /// Needs Accessibility; the rules check that before. The flags are set
    /// to what the key carries by itself: a source with the HID state copies
    /// the modifiers still held, and Telekin's ⇧ of ⇧F12 may still be down,
    /// which would send ⇧Return. F-keys carry the function flag, as from a
    /// real keyboard.
    static func press(_ key: ProfileKey) {
        guard let (code, flags) = virtualKey(key) else { return }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                                virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Key codes from HIToolbox (Events.h).
    static func virtualKey(_ key: ProfileKey) -> (CGKeyCode, CGEventFlags)? {
        let fKey = CGEventFlags.maskSecondaryFn
        switch key {
        case .none: return nil
        case .return: return (CGKeyCode(kVK_Return), [])
        case .escape: return (CGKeyCode(kVK_Escape), [])
        case .f13: return (CGKeyCode(kVK_F13), fKey)
        case .f14: return (CGKeyCode(kVK_F14), fKey)
        case .f15: return (CGKeyCode(kVK_F15), fKey)
        case .f16: return (CGKeyCode(kVK_F16), fKey)
        case .f17: return (CGKeyCode(kVK_F17), fKey)
        case .f18: return (CGKeyCode(kVK_F18), fKey)
        case .f19: return (CGKeyCode(kVK_F19), fKey)
        case .f20: return (CGKeyCode(kVK_F20), fKey)
        }
    }

    /// The modifiers held right now, for the log: "⇧⌘" or "none".
    static func heldModifiers() -> String {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let names: [(CGEventFlags, String)] = [(.maskControl, "⌃"), (.maskAlternate, "⌥"),
                                               (.maskShift, "⇧"), (.maskCommand, "⌘")]
        let held = names.filter { flags.contains($0.0) }.map(\.1).joined()
        return held.isEmpty ? "none" : held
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

    /// The input sources matching `filter`: every one macOS knows with
    /// `includeAll`, else only the enabled ones.
    private static func list(_ filter: [CFString: Any], includeAll: Bool = true) -> [TISInputSource] {
        (TISCreateInputSourceList(filter as CFDictionary, includeAll)?.takeRetainedValue() as? [TISInputSource]) ?? []
    }

    static func diva(includeAll: Bool = true) -> TISInputSource? {
        list([kTISPropertyBundleID: Wire.imeBundleID], includeAll: includeAll).first
    }

    /// At app start no dictation runs, so Diva's source being selected is a
    /// leftover (the app died during a dictation): switches to the ASCII
    /// capable layout. Returns that layout's id when it switched.
    static func leaveDiva() -> String? {
        guard id(of: TISCopyCurrentKeyboardInputSource().takeRetainedValue()) == Wire.imeBundleID else { return nil }
        guard let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else {
            DivaLog.write("app", "Diva's input source is selected and no ASCII capable layout was found to switch to")
            return nil
        }
        let status = TISSelectInputSource(layout)
        guard status == noErr else {
            DivaLog.write("app", "switching from Diva's input source to \(id(of: layout)) failed: TISSelectInputSource \(status)")
            return nil
        }
        return id(of: layout)
    }

    static func select(_ sourceID: String) {
        if let s = list([kTISPropertyInputSourceID: sourceID]).first { TISSelectInputSource(s) }
    }

    /// The TISSelectInputSource status; -1 when macOS does not list Diva's source.
    @discardableResult
    static func selectDiva() -> OSStatus {
        guard let s = diva() else { return -1 }
        return TISSelectInputSource(s)
    }

    static var imeRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Wire.imeBundleID).isEmpty
    }

    /// Starts the installed input method in the background (it has no window).
    /// macOS would start it on the first switch to Diva's source, but that
    /// launch failed on the author's Mac (imklaunchagent: LaunchInputMethod() -50) and
    /// is slow on a cold start; a running input method is found at once.
    static func launchIME() async -> String? {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        config.createsNewApplicationInstance = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: imeInstalled, configuration: config)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private static var imeInside: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/DivaIME.app") }
    private static var imeInstalled: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods/DivaIME.app")
    }

    private static func version(_ url: URL) -> String? {
        Bundle(url: url)?.infoDictionary?["CFBundleVersion"] as? String
    }

    /// Whether macOS lists the source among the enabled ones (read only).
    private static func enabled() -> Bool { diva(includeAll: false) != nil }

    /// Read-only: what the rules call input_source_ready, and why not. Safe to
    /// call as often as needed. It never calls TISEnableInputSource: macOS
    /// answers noErr, changes nothing, and opens System Settings by itself.
    static func status() -> (ready: Bool, failure: String?) {
        guard diva() != nil else { return (false, "macOS kennt die Eingabequelle nicht") }
        return enabled() ? (true, nil) : (false, "„Diva“ fehlt unter Tastatur → Texteingabe → Eingabequellen")
    }

    /// At start: copies the bundled input method to where macOS loads it from
    /// when it is missing or older, and registers it only when macOS does not
    /// know it (see `imeInstallPlan`). The files are replaced in one step, so
    /// the source never disappears while it is enabled.
    static func install() -> String? {
        let fm = FileManager.default
        let plan = imeInstallPlan(installedVersion: fm.fileExists(atPath: imeInstalled.path) ? version(imeInstalled) ?? "" : nil,
                                  bundledVersion: version(imeInside) ?? "0", knownToSystem: diva() != nil)
        guard fm.fileExists(atPath: imeInside.path) else { return "DivaIME.app fehlt im Bundle" }
        do {
            if plan.copy {
                try fm.createDirectory(at: imeInstalled.deletingLastPathComponent(), withIntermediateDirectories: true)
                let staged = imeInstalled.deletingLastPathComponent().appendingPathComponent(".DivaIME.new.app")
                try? fm.removeItem(at: staged)
                try fm.copyItem(at: imeInside, to: staged)
                if fm.fileExists(atPath: imeInstalled.path) {
                    _ = try fm.replaceItemAt(imeInstalled, withItemAt: staged)
                } else {
                    try fm.moveItem(at: staged, to: imeInstalled)
                }
                // The running old input method would keep serving; the next use starts the new one.
                for app in NSRunningApplication.runningApplications(withBundleIdentifier: Wire.imeBundleID) {
                    app.terminate()
                }
                // Not needed for the name (probe/nameless-row), but keeps Launch Services' record current.
                LSRegisterURL(imeInstalled as CFURL, true)
            }
            if plan.register {
                let status = TISRegisterInputSource(imeInstalled as CFURL)
                if status != noErr { return "TISRegisterInputSource: \(status)" }
            }
        } catch {
            return error.localizedDescription
        }
        dropStaleSettingsCache()
        return nil
    }

    /// System Settings' keyboard pane keeps its own input source list and macOS
    /// does not rebuild it after an install (see `settingsCacheIsStale`). When it
    /// does not list Diva, remove it; the pane builds a fresh one when it opens.
    /// It is a cache: removing it loses nothing.
    private static func dropStaleSettingsCache() {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return }
        let dir = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("com.apple.Keyboard-Settings.extension")
        let kbdx = dir.appendingPathComponent("com.apple.IntlDataCache.le.kbdx")
        guard settingsCacheIsStale(try? Data(contentsOf: kbdx), imeBundlePath: imeInstalled.path) else { return }
        for name in ["com.apple.IntlDataCache.le.kbdx", "com.apple.IntlDataCache.le"] {
            do {
                try FileManager.default.removeItem(at: dir.appendingPathComponent(name))
            } catch CocoaError.fileNoSuchFile {
            } catch {
                DivaLog.write("app", "could not remove System Settings' stale input source cache \(name): \(error)")
            }
        }
    }
}

// MARK: IPC

/// App side of the two local ports. Sends are blocking calls with a timeout,
/// so they run off the main thread.
final class IMEPort: @unchecked Sendable {
    /// Seconds a send may take, and a reply to arrive.
    private static let sendTimeout: CFTimeInterval = 1.0
    private static let replyTimeout: CFTimeInterval = 1.0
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
        guard let port else {
            DivaLog.write("app", "port \(Wire.appPort) could not be created (name taken?): the input method cannot reach the app")
            return
        }
        CFMessagePortSetDispatchQueue(port, .main)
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
                                                      Self.sendTimeout, Self.replyTimeout, CFRunLoopMode.defaultMode.rawValue, &reply)
                guard status == kCFMessagePortSuccess, let reply else { return cont.resume(returning: nil) }
                cont.resume(returning: String(data: reply.takeRetainedValue() as Data, encoding: .utf8))
            }
        }
    }
}
