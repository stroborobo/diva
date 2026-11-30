// The spec's rules as one pure function: (state, event) -> (state, effects).
// Nothing here touches macOS; the app turns effects into actions and system
// reports into events.
import Foundation

public enum ModelState: Equatable, Sendable {
    case missing, loading, ready
    case failed(String)
}

public enum MicrophoneState: Equatable, Sendable { case granted, missing, undecided }

public enum DictationStatus: Equatable, Sendable { case starting, listening, committing }

public enum RefuseReason: Equatable, Sendable {
    case modelNotReady, noMicrophone, noAccessibility, noInputSource, noTextField
}

/// Diva's short tones, each a different system sound (the edge picks which).
public enum Tone: Equatable, Sendable { case start, end, aborted, command, warning }

public enum SettingsPane: Equatable, Sendable { case microphone, accessibility, keyboard }

/// When Diva hands the front back to the app after switching to its input
/// source; whenNoField: only if no field of that app is attached right after
/// the switch.
public enum Reactivation: String, CaseIterable, Equatable, Sendable {
    case never
    case whenNoField = "when_no_field"
    case always
}

/// The key a profile presses before start or after commit. F13–F20 are on
/// no keyboard here, so an app can bind them freely.
public enum ProfileKey: String, CaseIterable, Sendable {
    case none, `return`, escape, f13, f14, f15, f16, f17, f18, f19, f20
}

public struct Profile: Equatable, Sendable {
    public var bundleID: String
    public var name: String
    public var keyBeforeStart: ProfileKey
    public var keyAfterCommit: ProfileKey
    public var language: String?
    /// After the switch to Diva, Diva activates itself and then this app
    /// again: an app that attaches the input method only when it becomes
    /// active (WoW) then attaches it.
    public var reactivateAfterSwitch: Reactivation

    public init(bundleID: String, name: String, keyBeforeStart: ProfileKey = .none,
                keyAfterCommit: ProfileKey = .none, language: String? = nil, reactivateAfterSwitch: Reactivation = .never) {
        self.bundleID = bundleID
        self.name = name
        self.keyBeforeStart = keyBeforeStart
        self.keyAfterCommit = keyAfterCommit
        self.language = language
        self.reactivateAfterSwitch = reactivateAfterSwitch
    }

    var pressesKeys: Bool { keyBeforeStart != .none || keyAfterCommit != .none }
}

public struct Dictation: Equatable, Sendable {
    public var targetBundleID: String?
    public var language: String?
    public var status: DictationStatus
    public var previousInputSource: String
    public var committed: String
    public var marked: String
    /// The target language of this dictation; nil: no translation.
    public var translateTo: String?
    /// Keyword mode of the app, and no language heard yet: the placeholder reads "TR …".
    public var awaitingLanguage = false
    /// Started with "Diva" but no command was understood: everything heard stays
    /// marked, nothing is committed, and the text is dropped at stop.
    public var rejected = false
    /// A voice command was heard in this dictation.
    public var commandHeard = false
}

public struct AppState: Equatable, Sendable {
    public var model: ModelState = .missing
    public var microphone: MicrophoneState = .undecided
    public var accessibility = false
    public var inputSourceReady = false
    public var inputSourceFailure: String?
    public var ownBundleID: String
    public var quitting = false
    public var profiles: [Profile] = []
    public var dictation: Dictation?
    /// Translation modes per app, in memory only.
    public var modes: [TranslationMode] = []

    public init(ownBundleID: String, profiles: [Profile] = []) {
        self.ownBundleID = ownBundleID
        self.profiles = profiles
    }
}

public enum Event: Equatable, Sendable {
    case appStarted(modelOnDisk: Bool, microphone: MicrophoneState, accessibility: Bool,
                    inputSourceReady: Bool, inputSourceFailure: String?)
    case downloadModel, retryModel
    case modelLoaded
    case modelLoadFailed(String)
    case requestMicrophone, openAccessibilitySettings, openInputSourceSettings
    case microphoneChecked(MicrophoneState)
    case accessibilityChecked(Bool)
    case inputSourceChecked(ready: Bool, failure: String?)
    /// The one global hotkey; start or stop depends on the state.
    case hotkeyPressed(targetBundleID: String?, activeInputSource: String)
    case fieldChecked(hasTextField: Bool)
    /// `speechHeard`: seconds of speech since the dictation began (silence
    /// and noise don't count).
    case textRecognized(confirmed: String, volatile: String, speechHeard: Double)
    case finalTextRecognized(rest: String)
    /// The recognition layer found a voice command in the first shown text.
    case voiceCommandHeard(TranslationCommand, language: String?)
    case voiceCommandNotUnderstood
    /// Keyword mode: a language name starts the first shown text.
    case translationKeywordHeard(language: String)
    case translationReady(String)
    case finalTranslationReady(String)
    case translationFailed(String)
    case focusLeft
    case addProfile(bundleID: String, name: String)
    case changeProfile(bundleID: String, keyBeforeStart: ProfileKey, keyAfterCommit: ProfileKey,
                       reactivateAfterSwitch: Reactivation, language: String?)
    case removeProfile(bundleID: String)
    case quit
}

public enum Effect: Equatable, Sendable {
    case modelLoadRequested
    case settingsShown
    case microphoneRequested
    case systemSettingsOpened(SettingsPane)
    case keyPressed(ProfileKey)
    case fieldCheckRequested(after: Duration)
    case inputSourceSwitchedToDiva
    case appReactivationRequested(bundleID: String, Reactivation)
    case listeningStarted(language: String?)
    case tonePlayed(Tone)
    /// The marked text goes away without committing anything.
    case markedTextRemoved
    case dictationRefused(RefuseReason)
    case textCommittedIntoField(String)
    /// `committable`: false for a placeholder or a rejected dictation's words, which
    /// are never committed (not even by an input method whose app is gone).
    case markedTextShown(String, committable: Bool = true)
    /// Translate confirmed plus volatile (without the keyword) as a whole.
    case translationRequested(target: String, confirmed: String, volatile: String)
    case finalRecognitionRequested
    case inputSourceRestored(String)
    case recognitionDiscarded
    case quit
}

// These three carry the spec's config values `field_check_after`,
// `field_attach_timeout` and `first_text_after_speech`; `Steady.agreeing`
// (Hearing.swift) is `steady_decodes`.
public let fieldCheckAfter: Duration = .milliseconds(150)
/// How long Diva waits for its input method to attach to a field.
public let fieldAttachTimeout: Duration = .milliseconds(300)
/// Recognitions after less speech are ignored: mostly an unfinished first word.
public let firstTextAfterSpeech = 1.5
/// Shown in the field from the start until the first text replaces it.
public let listeningMark = "…"

/// The text a dictation still has to commit when the final recognition is in.
/// Text in the field is never taken back: a final text that does not extend
/// the committed one adds nothing.
public func finalRest(final: String, committed: String) -> String {
    final.hasPrefix(committed) ? String(final.dropFirst(committed.count)) : ""
}

extension AppState {
    public func profile(for bundleID: String?) -> Profile? {
        guard let bundleID else { return nil }
        return profiles.first { $0.bundleID == bundleID }
    }

    /// Why the hotkey would be refused right now; nil when Diva is ready.
    func refusal(for profile: Profile?) -> RefuseReason? {
        if model != .ready { return .modelNotReady }
        if microphone != .granted { return .noMicrophone }
        if !inputSourceReady { return .noInputSource }
        if (profile?.pressesKeys ?? false) && !accessibility { return .noAccessibility }
        return nil
    }
}

extension Dictation {
    /// What the field shows while nothing is marked: "…", with the mode in front.
    var placeholder: String {
        if let target = translateTo { return "\(Languages.display(target)) \(listeningMark)" }
        return awaitingLanguage ? "TR \(listeningMark)" : listeningMark
    }
}

extension AppState {
    mutating func setMode(_ bundleID: String?, target: String?) {
        if let i = modes.firstIndex(where: { $0.bundleID == bundleID }) {
            modes[i].target = target
        } else {
            modes.append(TranslationMode(bundleID: bundleID, target: target))
        }
    }
}

public func reduce(_ state: AppState, _ event: Event) -> (AppState, [Effect]) {
    var s = state
    var fx: [Effect] = []

    switch event {
    case let .appStarted(onDisk, microphone, accessibility, inputSourceReady, failure):
        s.model = onDisk ? .loading : .missing
        s.microphone = microphone
        s.accessibility = accessibility
        s.inputSourceReady = inputSourceReady
        s.inputSourceFailure = failure
        s.quitting = false
        if onDisk { fx.append(.modelLoadRequested) }
        if !onDisk || microphone != .granted || !accessibility || !inputSourceReady {
            fx.append(.settingsShown)
        }

    case .downloadModel:
        if s.model == .missing { s.model = .loading; fx.append(.modelLoadRequested) }

    case .retryModel:
        if case .failed = s.model { s.model = .loading; fx.append(.modelLoadRequested) }

    case .modelLoaded:
        s.model = .ready

    case let .modelLoadFailed(reason):
        s.model = .failed(reason)

    case .requestMicrophone:
        switch s.microphone {
        case .undecided: fx.append(.microphoneRequested)
        case .missing: fx.append(.systemSettingsOpened(.microphone))
        case .granted: break
        }

    case .openAccessibilitySettings:
        if !s.accessibility { fx.append(.systemSettingsOpened(.accessibility)) }

    case .openInputSourceSettings:
        if !s.inputSourceReady { fx.append(.systemSettingsOpened(.keyboard)) }

    case let .microphoneChecked(m): s.microphone = m
    case let .accessibilityChecked(g): s.accessibility = g
    case let .inputSourceChecked(ready, failure):
        s.inputSourceReady = ready
        s.inputSourceFailure = failure

    case let .hotkeyPressed(target, active):
        if let d = s.dictation {
            // Stop only while listening; starting and committing ignore it.
            if d.status == .listening {
                s.dictation?.status = .committing
                fx.append(.finalRecognitionRequested)
            }
            break
        }
        let profile = s.profile(for: target)
        let mode = s.modes.first { $0.bundleID == target }
        if let reason = s.refusal(for: profile) {
            fx += [.tonePlayed(.warning), .dictationRefused(reason)]
            break
        }
        s.dictation = Dictation(targetBundleID: target, language: profile?.language,
                                status: .starting, previousInputSource: active,
                                committed: "", marked: "", translateTo: mode?.target,
                                awaitingLanguage: mode != nil && mode?.target == nil)
        if let key = profile?.keyBeforeStart, key != .none { fx.append(.keyPressed(key)) }
        fx.append(.inputSourceSwitchedToDiva)
        if let profile, profile.reactivateAfterSwitch != .never {
            fx.append(.appReactivationRequested(bundleID: profile.bundleID, profile.reactivateAfterSwitch))
        }
        // Last: the app runs effects in order, and the field check waits for
        // the switch and the reactivation.
        fx.append(.fieldCheckRequested(after: fieldCheckAfter))

    case let .fieldChecked(hasField):
        guard let d = s.dictation, d.status == .starting else { break }
        if s.quitting {
            s.dictation = nil
            fx += [.inputSourceRestored(d.previousInputSource), .quit]
        } else if hasField {
            s.dictation?.status = .listening
            s.dictation?.marked = listeningMark
            fx += [.markedTextShown(d.placeholder, committable: false), .listeningStarted(language: d.language), .tonePlayed(.start)]
        } else {
            s.dictation = nil
            fx += [.inputSourceRestored(d.previousInputSource), .tonePlayed(.warning),
                   .dictationRefused(.noTextField)]
        }

    case let .textRecognized(confirmed, volatile, speechHeard):
        guard var d = s.dictation, d.status == .listening else { break }
        if d.rejected {
            let all = confirmed + volatile
            d.marked = all.isEmpty ? listeningMark : all
            fx.append(.markedTextShown(d.marked, committable: false))
            s.dictation = d
            break
        }
        if let target = d.translateTo {
            // A translation of a growing sentence changes word order: nothing
            // is committed before the stop.
            fx.append(.translationRequested(target: target, confirmed: confirmed, volatile: volatile))
            break
        }
        guard speechHeard >= firstTextAfterSpeech else { break }
        // The first text that reaches the rules was checked: no language is coming.
        d.awaitingLanguage = false
        // Whenever nothing is marked, the "…" says Diva still listens.
        let shown = volatile.isEmpty ? d.placeholder : volatile
        // Text in the field is never taken back: a confirmed text that does
        // not extend the committed one commits nothing.
        if confirmed.count > d.committed.count, confirmed.hasPrefix(d.committed) {
            fx.append(.textCommittedIntoField(String(confirmed.dropFirst(d.committed.count))))
            d.committed = confirmed
        }
        d.marked = shown
        fx.append(.markedTextShown(shown, committable: !volatile.isEmpty))
        s.dictation = d

    case let .voiceCommandHeard(command, language):
        // Also while committing: a dictation too short for the first-text check is checked at stop.
        guard var d = s.dictation, d.status != .starting, d.committed.isEmpty else { break }
        if command == .once || command == .always, language == nil { break }
        fx.append(.tonePlayed(.command))
        d.awaitingLanguage = false
        d.commandHeard = true
        let target: String? = (command == .once || command == .always) ? language : nil
        switch command {
        case .once: break
        case .always, .keywordsOn: s.setMode(d.targetBundleID, target: target)
        case .off: s.modes.removeAll { $0.bundleID == d.targetBundleID }
        }
        d.translateTo = target
        s.dictation = d

    case .voiceCommandNotUnderstood:
        guard let d = s.dictation, d.status != .starting, d.committed.isEmpty else { break }
        s.dictation?.awaitingLanguage = false
        s.dictation?.rejected = true
        s.dictation?.translateTo = nil
        fx.append(.tonePlayed(.warning))

    case let .translationKeywordHeard(language):
        guard var d = s.dictation, d.status != .starting, d.committed.isEmpty,
              s.modes.contains(where: { $0.bundleID == d.targetBundleID && $0.target == nil }) else { break }
        d.translateTo = language
        d.awaitingLanguage = false
        s.dictation = d

    case let .translationReady(translated):
        guard var d = s.dictation, d.status == .listening, d.translateTo != nil else { break }
        d.marked = translated.isEmpty ? listeningMark : translated
        fx.append(.markedTextShown(translated.isEmpty ? d.placeholder : translated, committable: !translated.isEmpty))
        s.dictation = d

    case let .translationFailed(reason):
        _ = reason  // goes into Diva.log at the edge
        guard let d = s.dictation, d.status != .starting, d.translateTo != nil else { break }
        s.dictation?.translateTo = nil
        fx.append(.tonePlayed(.warning))

    case let .finalTranslationReady(translated):
        guard let d = s.dictation, d.status == .committing, d.translateTo != nil else { break }
        fx += [.textCommittedIntoField(translated), .inputSourceRestored(d.previousInputSource)]
        if let key = s.profile(for: d.targetBundleID)?.keyAfterCommit, key != .none { fx.append(.keyPressed(key)) }
        // A dictation that was only a command already played the command tone.
        if !(d.commandHeard && d.committed.isEmpty && translated.isEmpty) { fx.append(.tonePlayed(.end)) }
        s.dictation = nil
        if s.quitting { fx.append(.quit) }

    case let .finalTextRecognized(rest):
        guard let d = s.dictation, d.status == .committing, d.translateTo == nil else { break }
        if d.rejected {
            fx += [.markedTextRemoved, .inputSourceRestored(d.previousInputSource)]
            if let key = s.profile(for: d.targetBundleID)?.keyAfterCommit, key != .none { fx.append(.keyPressed(key)) }
            s.dictation = nil
            if s.quitting { fx.append(.quit) }
            break
        }
        fx += [.textCommittedIntoField(rest), .inputSourceRestored(d.previousInputSource)]
        if let key = s.profile(for: d.targetBundleID)?.keyAfterCommit, key != .none { fx.append(.keyPressed(key)) }
        if !(d.commandHeard && d.committed.isEmpty && rest.isEmpty) { fx.append(.tonePlayed(.end)) }
        s.dictation = nil
        if s.quitting { fx.append(.quit) }

    case .focusLeft:
        guard let d = s.dictation, d.status != .committing else { break }
        // The "…" is a placeholder, not text: it is never committed.
        if d.status == .listening, d.marked != listeningMark, !d.rejected { fx.append(.textCommittedIntoField(d.marked)) }
        fx += [.inputSourceRestored(d.previousInputSource), .recognitionDiscarded]
        if d.status == .listening { fx.append(.tonePlayed(.aborted)) }
        s.dictation = nil
        if s.quitting { fx.append(.quit) }

    case let .addProfile(bundleID, name):
        guard bundleID != s.ownBundleID, !s.profiles.contains(where: { $0.bundleID == bundleID })
        else { break }
        s.profiles.append(Profile(bundleID: bundleID, name: name))

    case let .changeProfile(bundleID, before, after, reactivate, language):
        if let i = s.profiles.firstIndex(where: { $0.bundleID == bundleID }) {
            s.profiles[i].keyBeforeStart = before
            s.profiles[i].keyAfterCommit = after
            s.profiles[i].reactivateAfterSwitch = reactivate
            s.profiles[i].language = language
        }

    case let .removeProfile(bundleID):
        s.profiles.removeAll { $0.bundleID == bundleID }

    case .quit:
        guard let d = s.dictation else { fx.append(.quit); break }
        s.quitting = true
        if d.status == .listening {
            s.dictation?.status = .committing
            fx.append(.finalRecognitionRequested)
        }
    }
    return (s, fx)
}
