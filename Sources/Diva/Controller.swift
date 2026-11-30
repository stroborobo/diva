// Runs the rules: events in, reduce, effects out through the macOS edge.
// Effects run one after another (a commit is acknowledged by the input
// method before the input source goes back and Return is pressed).
import AppKit
import DivaCore

/// Waits of the shell around macOS and the input method; the log texts quote them.
private enum Timing {
    /// How long Diva waits for a freshly started input method to answer, and how often it asks.
    static let imeStart: Duration = .seconds(3)
    static let imePing: Duration = .milliseconds(50)
    /// How long an app switch may take to show in `frontmostApplication`, and how often to look.
    static let frontmost: Duration = .milliseconds(300)
    static let frontmostPoll: Duration = .milliseconds(10)
    /// The field check asks the input method this often within `fieldAttachTimeout`.
    static let fieldPolls = 10
}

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
    /// When the last ⇧F12 arrived; the log counts each step from it.
    private var hotkeyAt = ContinuousClock.now
    /// Text committed into the field during this dictation, and when it began:
    /// for the recording.
    private var committedSoFar = ""
    private var dictationStart = Date()
    private var dictationLanguage: String?
    /// Marked text goes out on every decode: a down input method logs once.
    private var markFailures = FirstFailureOnly()
    private let translator = Translator()
    /// The command and keyword check of the running dictation (recognition layer).
    private var gate = VoiceGate(keywordMode: false)
    /// One live translation runs at a time; the newest request waits for it
    /// (the translation of a growing sentence only needs its latest state).
    private var translationRunning: Task<Void, Never>?
    private var translationQueue = TranslationQueue()
    /// Counts dictations: a translation of an earlier one is dropped.
    private var dictationID = 0
    /// The first field check since the start may reactivate the app once.
    private var restartRetried = false
    /// When the last dictation ended (the input source was restored).
    private var lastEnd: Date?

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
        DivaLog.rotateIfLarge()
        Self.deleteOldRecordings()
        handleTermination()
        ime.listen { [weak self] in self?.send(.focusLeft) }
        if let failure = hotkey.register({ [weak self] in self?.hotkeyPressed() }) {
            log("⇧F12 could not be registered: \(failure)")
        }
        log("started, version \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")")
        let installFailure = InputSource.install()
        // A dictation cut short by a dead app (a kill, `make install`) can leave
        // Diva's source selected, and no dictation of this run owns it.
        if let id = InputSource.leaveDiva() { log("Diva's input source was still selected; switched back to \(id)") }
        var input = InputSource.status()
        log("input method install: \(installFailure ?? "ok"); source ready: \(input.ready)\(input.failure.map { " (\($0))" } ?? "")")
        if let installFailure, !input.ready { input.failure = installFailure }
        // A dictation of an earlier run may still be open in the input method
        // (the app restarted faster than its watchdog looks): end it.
        Task {
            if await ensureIME(), await ime.send(.end) == nil { log("input method did not take the end of a leftover dictation") }
        }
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
            do { try ProfileFile.save(next.profiles, to: profilesURL) } catch { log("profiles.json not saved: \(error)") }
        }
        for effect in fx {
            if case let .dictationRefused(reason) = effect { log("hotkey refused: \(reason)") }
        }
        fx.forEach { effects.yield($0) }
    }

    /// Every tone is Diva's own, synthesized (spec 0.4.4).
    /// Each tone is kept until it has finished: a second tone must not release
    /// (and so cut) the one still sounding.
    private var playing: [NSSound] = []
    private func playTone(_ tone: Tone) {
        guard let sound = NSSound(data: ToneSynth.wav(tone)) else { return }
        playing.append(sound)
        sound.play()
        let keep = sound.duration + 0.2
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(keep))
            self?.playing.removeAll { $0 === sound }
        }
    }

    /// SIGTERM (make install, logout, Activity Monitor) goes the way of Quit:
    /// a running dictation is committed first.
    private var termination: DispatchSourceSignal?
    private func handleTermination() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.log("SIGTERM: quitting like Quit")
            self?.send(.quit)
        }
        source.resume()
        termination = source
    }

    private func log(_ message: String) { DivaLog.write("app", message) }

    /// The input method must run and answer before Diva switches to it.
    /// Waits up to `Timing.imeStart` after starting it; returns whether it answers.
    @discardableResult
    private func ensureIME() async -> Bool {
        let start = ContinuousClock.now
        if await ime.send(.ping) == "pong" { return true }
        log("input method not answering (running: \(InputSource.imeRunning)); starting it")
        if let failure = await InputSource.launchIME() { log("starting the input method failed: \(failure)") }
        while ContinuousClock.now - start < Timing.imeStart {
            if await ime.send(.ping) == "pong" {
                log("input method answers after \(ms(ContinuousClock.now - start)) ms")
                return true
            }
            try? await Task.sleep(for: Timing.imePing)
        }
        log("input method does not answer after \(ms(Timing.imeStart)) ms")
        return false
    }

    private func ms(_ d: Duration) -> Int { Int(d / .milliseconds(1)) }
    private var sinceHotkey: String { "+\(ms(ContinuousClock.now - hotkeyAt)) ms" }
    private var frontmost: String { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?" }

    /// Profile option `reactivate_after_switch`: WoW attaches the input
    /// method only when it becomes active, not when the source changes. So
    /// Diva activates itself (it has no window to show) and hands activation
    /// back. Every step is logged with its time, to see what it costs.
    /// when_no_field: only if no field of the app is attached right after
    /// the switch.
    private func reactivate(_ id: String, _ mode: Reactivation) async {
        if mode == .whenNoField {
            let reply = await ime.send(.hasField)
            guard reply != id else {
                log("reactivate: when_no_field, field of \(id) attached \(sinceHotkey): not reactivating")
                return
            }
            log("reactivate: when_no_field, no field of \(id) attached (input method: \(reply.map { $0.isEmpty ? "none" : $0 } ?? "unanswered")) \(sinceHotkey): reactivating")
        }
        guard let target = NSWorkspace.shared.frontmostApplication, target.bundleIdentifier == id else {
            log("reactivate: skipped, \(id) is not frontmost (frontmost \(frontmost))")
            return
        }
        let own = Bundle.main.bundleIdentifier
        // Diva's own windows (Settings, often open in the background) would
        // come to the front over the app when Diva activates: they are taken
        // off screen for the moment and put back behind the app afterwards.
        // Titled only: the menu bar item is a window too.
        let windows = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
        windows.forEach { $0.orderOut(nil) }
        defer { windows.forEach { $0.orderBack(nil) } }
        log("reactivate: activating Diva \(sinceHotkey), \(windows.count) of its windows taken off screen meanwhile")
        NSApp.activate()
        let diva = await waitForFrontmost(own)
        log("reactivate: Diva \(diva ? "frontmost" : "not frontmost after \(ms(Timing.frontmost)) ms") \(sinceHotkey); activating \(id)")
        NSApp.yieldActivation(to: target)
        let activated = target.activate()
        let back = await waitForFrontmost(id)
        log("reactivate: \(id) \(back ? "frontmost again" : "not frontmost after \(ms(Timing.frontmost)) ms") \(sinceHotkey) (activate returned \(activated)), frontmost \(frontmost)")
    }

    /// Polls every `Timing.frontmostPoll`, up to `Timing.frontmost`, until `id` is the frontmost app.
    private func waitForFrontmost(_ id: String?) async -> Bool {
        for _ in 0..<Int(Timing.frontmost / Timing.frontmostPoll) {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id { return true }
            try? await Task.sleep(for: Timing.frontmostPoll)
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id
    }

    private func hotkeyPressed() {
        hotkeyAt = ContinuousClock.now
        let front = NSWorkspace.shared.frontmostApplication
        log("⇧F12 in \(front?.bundleIdentifier ?? "?") (pid \(front?.processIdentifier ?? 0)), source \(InputSource.current()), dictation \(state.dictation.map { "\($0.status)" } ?? "none"), keys held \(Keys.heldModifiers())")
        recheck()
        let profile = state.profile(for: front?.bundleIdentifier)
        log("profile: \(profile.map { "\($0.name), key before \($0.keyBeforeStart.rawValue), key after \($0.keyAfterCommit.rawValue), reactivate \($0.reactivateAfterSwitch.rawValue), language \($0.language ?? "auto")" } ?? "none"); model \(state.model), microphone \(state.microphone), input source ready \(state.inputSourceReady), Accessibility \(state.accessibility)")
        send(.hotkeyPressed(targetBundleID: front?.bundleIdentifier,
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
        case let .keyPressed(key):
            log("pressing \(key.label) in \(frontmost) \(sinceHotkey), keys held \(Keys.heldModifiers())")
            Keys.press(key)
        case let .fieldCheckRequested(after): startFieldCheck(after: after)
        case .inputSourceSwitchedToDiva: await switchToDiva()
        case let .appReactivationRequested(id, mode): await reactivate(id, mode)
        case let .listeningStarted(language): await startListening(language: language)
        case .markedTextRemoved:
            if await ime.send(.commit, "") == nil { log("removal of the marked text not delivered to the input method") }
        case let .tonePlayed(tone): playTone(tone)
        case .dictationRefused: break
        case let .textCommittedIntoField(text):
            committedSoFar += text
            if await ime.send(.commit, text) == nil { log("commit of \(text.count) characters not delivered to the input method") }
        case let .markedTextShown(text, committable):
            let failed = await ime.send(committable ? .mark : .markPlaceholder, text) == nil
            if markFailures.shouldLog(failed: failed) { log("marked text of \(text.count) characters not delivered to the input method (further failures are not logged until one is delivered)") }
        case let .translationRequested(target, confirmed, volatile):
            requestLiveTranslation(target: target, text: confirmed + volatile)
        case .finalRecognitionRequested: requestFinalRecognition()
        case let .inputSourceRestored(id):
            log("restoring source \(id) \(sinceHotkey)")
            lastEnd = Date()
            await ime.send(.end)
            InputSource.select(id)
        case .recognitionDiscarded: await discardRecognition()
        case .quit:
            hotkey.unregister()
            await recognizer.unload()
            NSApp.terminate(nil)
        }
    }

    /// Comes after the switch and any reactivation: the reducer emits the
    /// check last and effects run in order, so this starts only then. The wait
    /// counts from that point, not from the hotkey.
    private func startFieldCheck(after: Duration) {
        Task {
            try? await Task.sleep(for: after)
            var found = await checkField()
            // After a restart the focused field may still be bound to the old input
            // method process, so the new one never attaches: the first dictation
            // reactivates the app once, which makes it attach again.
            // Not when the profile's own reactivation already ran for this press.
            let profileReactivated = state.profile(for: state.dictation?.targetBundleID)?.reactivateAfterSwitch ?? .never != .never
            let sinceEnd = lastEnd.map { Date().timeIntervalSince($0) }
            if FieldRetry.shouldRetry(found: found, firstSinceStart: !restartRetried, secondsSinceLastEnd: sinceEnd,
                                      profileReactivates: profileReactivated), let id = state.dictation?.targetBundleID {
                log("no field attached at the first dictation since the start or soon after an end: reactivating \(id) once")
                await reactivate(id, .always)
                found = await checkField()
            }
            restartRetried = true
            log("field check \(sinceHotkey): \(found ? "field attached" : "no field"), source \(InputSource.current()), frontmost \(frontmost)")
            send(.fieldChecked(hasTextField: found))
        }
    }

    private func switchToDiva() async {
        await ensureIME()
        let begun = await ime.send(.begin)
        let status = InputSource.selectDiva()
        log("switched to Diva \(sinceHotkey): begin \(begun == nil ? "unanswered" : "ok"), TISSelectInputSource \(status), source now \(InputSource.current()), frontmost \(frontmost)")
    }

    private func startListening(language: String?) async {
        committedSoFar = ""
        dictationStart = Date()
        dictationLanguage = language
        markFailures = FirstFailureOnly()
        gate = VoiceGate(keywordMode: state.dictation?.awaitingLanguage ?? false)
        dictationID += 1
        do {
            try await recognizer.start(language: language) { [weak self] confirmed, marked, heard in
                Task { @MainActor in self?.recognized(confirmed, marked, heard) }
            }
        } catch {
            log("recognizer failed to start: \(error)")
            send(.focusLeft)
        }
    }

    /// The recognition layer: commands and the keyword are looked for in the
    /// first shown text and never reach the rules as text.
    private func recognized(_ confirmed: String, _ marked: String, _ heard: Double) {
        guard state.dictation?.status == .listening else { return }
        let r = gate.filter(confirmed: confirmed, volatile: marked, speechHeard: heard)
        if r.hold { return }
        report(r.found)
        send(.textRecognized(confirmed: r.confirmed, volatile: r.volatile, speechHeard: heard))
    }

    private func report(_ found: VoiceGate.Found?) {
        switch found {
        case let .command(command, language)?:
            log("voice command \(command) \(sinceHotkey)\(language.map { ", language \($0)" } ?? "")")
            send(.voiceCommandHeard(command, language: language))
        case .notUnderstood?:
            log("voice command not understood \(sinceHotkey)")
            send(.voiceCommandNotUnderstood)
        case let .keyword(language)?:
            log("language keyword \(sinceHotkey): translating into \(language)")
            send(.translationKeywordHeard(language: language))
        case nil: break
        }
    }

    private func translationFailed(_ error: Error) {
        log("translation failed: \(error)")
        send(.translationFailed("\(error)"))
    }

    private func requestLiveTranslation(target: String, text: String) {
        let id = dictationID
        guard translationQueue.request(.init(dictation: id, target: target, text: text)) else { return }
        // Everything between two awaits runs on the main actor, so a request
        // cannot slip in between a runner's last look at the queue and its end.
        translationRunning = Task { @MainActor [weak self] in
            while let self, let job = self.translationQueue.next(for: id) {
                do {
                    let translated = try await self.translator.translate(job.text, to: job.target)
                    if self.dictationID == id { self.send(.translationReady(translated)) }
                } catch {
                    if self.dictationID == id { self.translationFailed(error) }
                }
            }
        }
    }

    /// The final text minus what is committed already is the rest; the
    /// recording keeps the committed text this dictation wrote plus that rest.
    private func requestFinalRecognition() {
        let committed = committedSoFar
        Task {
            let (heardText, summary) = await recognizer.finish()
            report(gate.finish(heardText))
            let all = gate.stripped(heardText)
            await translationRunning?.value
            // Read after the wait: a live translation that failed meanwhile
            // has ended the translation, and the rest is committed untranslated.
            if let target = state.dictation?.translateTo {
                do {
                    let translated = try await translator.translate(all, to: target)
                    if state.dictation?.translateTo == nil { throw Translator.Failure(description: "translation ended meanwhile") }
                    log("dictation done: \(summary.windows) windows, \(String(format: "%.1f", summary.audioSeconds)) s audio, translated into \(target), \(translated.count) characters")
                    send(.finalTranslationReady(translated))
                    keepRecording(summary, committed: translated)
                    return
                } catch {
                    translationFailed(error)
                }
            }
            let rest = finalRest(final: all, committed: committed)
            let extends = all.hasPrefix(committed)
            log("dictation done: \(summary.windows) windows, \(String(format: "%.1f", summary.audioSeconds)) s audio, final decode \(summary.finalDecoded ? "ok" : "failed or too short"), final rest \(rest.count) characters (\(rest.split(separator: " ").count) words)\(extends ? "" : ", final text does not extend the committed text")")
            send(.finalTextRecognized(rest: rest))
            keepRecording(summary, committed: committed + rest)
        }
    }

    private func discardRecognition() async {
        let summary = await recognizer.cancel()
        log("dictation ended by focus change: \(summary.windows) windows, \(String(format: "%.1f", summary.audioSeconds)) s audio")
        keepRecording(summary, committed: committedSoFar)
    }

    /// has_text_field: Diva has switched to its own input source; macOS
    /// attaches the input method only when a text field has the focus. Waits
    /// up to `fieldAttachTimeout` for that. Works without Accessibility.
    private func checkField() async -> Bool {
        let polls = Timing.fieldPolls
        let start = ContinuousClock.now
        let target = state.dictation?.targetBundleID
        var replies: [String?] = []
        defer {
            log("polls from \(ms(start - hotkeyAt)) ms to \(ms(ContinuousClock.now - hotkeyAt)) ms after ⇧F12: \(DivaLog.polls(replies, target: target)) (1 field of \(target ?? "?"), x another app's field, 0 none, - input method unanswered)")
        }
        for _ in 0..<polls {
            let reply = await ime.send(.hasField)
            replies.append(reply)
            if let reply, reply == target { return true }
            try? await Task.sleep(for: fieldAttachTimeout / polls)
        }
        return false
    }

    /// Deletes recordings older than 30 days (spec 0.4.8); at the start and after each new one.
    nonisolated private static func deleteOldRecordings() {
        Task.detached {
            let fm = FileManager.default
            guard let names = try? fm.contentsOfDirectory(atPath: Recording.folder.path) else { return }
            let old = Recording.expired(names, now: Date())
            for name in old { try? fm.removeItem(at: Recording.folder.appendingPathComponent(name)) }
            if !old.isEmpty { DivaLog.write("app", "recordings deleted (older than \(Recording.keepDays) days): \(old.count) files") }
        }
    }

    /// Writes the dictation's audio and results to Recordings/ (test phase;
    /// off with `defaults write de.stroborobo.Diva keepRecordings -bool false`).
    private func keepRecording(_ summary: Recognizer.Summary, committed: String) {
        guard UserDefaults.standard.object(forKey: Recording.defaultsKey) as? Bool ?? true, !summary.audio.isEmpty else { return }
        let start = dictationStart, language = dictationLanguage
        Task.detached {
            let dir = Recording.folder
            let stem = Recording.stem(start)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try Recording.wav(summary.audio).write(to: dir.appendingPathComponent(stem + ".wav"), options: .atomic)
                try Recording.transcript(start: start, audioSeconds: summary.audioSeconds, windows: summary.windows,
                                         language: language, results: summary.results, committed: committed)
                    .write(to: dir.appendingPathComponent(stem + ".txt"), atomically: true, encoding: .utf8)
                DivaLog.write("app", "recording kept: \(stem).wav")
                Self.deleteOldRecordings()
            } catch {
                DivaLog.write("app", "recording not written: \(error.localizedDescription)")
            }
        }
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
