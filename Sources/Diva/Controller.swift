// Runs the rules: events in, reduce, effects out through the macOS edge.
// Effects run one after another (a commit is acknowledged by the input
// method before the input source goes back and Return is pressed).
import AppKit
import DivaCore
import FluidAudio

@MainActor
final class Controller: ObservableObject {
    @Published private(set) var state: AppState
    @Published private(set) var profilesError: String?

    private let recognizer = Recognizer()
    private let ime = IMEPort()
    private let hotkey = Hotkey()
    private let effects: AsyncStream<Effect>.Continuation
    private let profilesURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Diva/profiles.json")
    var showSettings: () -> Void = {}

    init() {
        var profiles: [Profile] = []
        var failure: String?
        do { profiles = try ProfileFile.load(from: profilesURL) } catch { failure = "\(error)" }
        state = AppState(ownBundleID: Wire.appBundleID, profiles: profiles)
        profilesError = failure
        let (stream, continuation) = AsyncStream<Effect>.makeStream()
        effects = continuation
        Task { [weak self] in
            for await effect in stream { await self?.run(effect) }
        }
    }

    func start() {
        ime.listen { [weak self] in self?.send(.focusLeft) }
        if !hotkey.register({ [weak self] in self?.hotkeyPressed() }) {
            NSLog("Diva: ⇧F12 could not be registered")
        }
        let installFailure = InputSource.install()
        var input = InputSource.status()
        if let installFailure, !input.ready { input.failure = installFailure }
        send(.appStarted(modelOnDisk: Recognizer.modelOnDisk(), microphone: Permissions.microphone(),
                         accessibility: Permissions.accessibility(), inputSourceReady: input.ready,
                         inputSourceFailure: input.failure))
    }

    /// Permissions and the input source are checked when the settings come to the front.
    func recheck() {
        send(.microphoneChecked(Permissions.microphone()))
        send(.accessibilityChecked(Permissions.accessibility()))
        let input = InputSource.status()
        send(.inputSourceChecked(ready: input.ready, failure: input.failure))
    }

    func send(_ event: Event) {
        let before = state.profiles
        let (next, fx) = reduce(state, event)
        state = next
        if next.profiles != before, profilesError == nil {
            do { try ProfileFile.save(next.profiles, to: profilesURL) } catch { NSLog("Diva: profiles.json: \(error)") }
        }
        fx.forEach { effects.yield($0) }
    }

    private func hotkeyPressed() {
        recheck()
        send(.hotkeyPressed(targetBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                            activeInputSource: InputSource.current()))
    }

    private func run(_ effect: Effect) async {
        switch effect {
        case .modelLoadRequested:
            Task {
                do { try await recognizer.load(); send(.modelLoaded) } catch { send(.modelLoadFailed("\(error.localizedDescription)")) }
            }
        case .settingsShown: showSettings()
        case .microphoneRequested:
            send(.microphoneChecked(await Permissions.requestMicrophone()))
        case let .systemSettingsOpened(pane): Permissions.open(pane)
        case .returnPressed: Keys.pressReturn()
        case let .fieldCheckRequested(after):
            Task {
                try? await Task.sleep(for: after)
                send(.fieldChecked(hasTextField: await checkField()))
            }
        case .inputSourceSwitchedToDiva:
            await ime.send(.begin)
            InputSource.selectDiva()
        case let .listeningStarted(language):
            do {
                try await recognizer.start(language: language) { [weak self] confirmed, marked, heard in
                    Task { @MainActor in
                        self?.send(.textRecognized(confirmed: confirmed, volatile: marked, audioHeard: heard))
                    }
                }
            } catch {
                NSLog("Diva: recognizer: \(error)")
                NSSound(named: "Basso")?.play()
                send(.focusLeft)
            }
        case .warningTonePlayed: (NSSound(named: "Basso") ?? NSSound(named: "Funk"))?.play()
        case .dictationRefused: break
        case let .textCommittedIntoField(text): await ime.send(.commit, text)
        case let .markedTextShown(text): await ime.send(.mark, text)
        case .finalRecognitionRequested:
            let committed = state.dictation?.committed ?? ""
            Task {
                let all = await recognizer.finish()
                // Text in the field is never taken back: a final text that
                // doesn't extend what is committed adds nothing.
                let rest = all.hasPrefix(committed) ? String(all.dropFirst(committed.count)) : ""
                send(.finalTextRecognized(rest: rest))
            }
        case let .inputSourceRestored(id):
            await ime.send(.end)
            InputSource.select(id)
        case .recognitionDiscarded: await recognizer.cancel()
        case .quit:
            hotkey.unregister()
            await recognizer.unload()
            NSApp.terminate(nil)
        }
    }

    /// has_text_field: Diva has switched to its own input source; macOS
    /// attaches the input method only when a text field has the focus. Waits
    /// up to `fieldAttachTimeout` for that. Works without Accessibility.
    private func checkField() async -> Bool {
        let polls = 10
        for _ in 0..<polls {
            if await ime.send(.hasField) == "1" { return true }
            try? await Task.sleep(for: fieldAttachTimeout / polls)
        }
        return false
    }

    // MARK: settings actions

    func runningAppsForProfile() -> [(bundleID: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .filter { id, _ in id != Wire.appBundleID && !state.profiles.contains { $0.bundleID == id } }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
}
