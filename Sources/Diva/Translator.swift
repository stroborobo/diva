// Apple's Translation framework, on the Mac (no network for the text; macOS
// downloads language data itself). TranslationSession(installedSource:target:)
// runs without a SwiftUI view (probe/translation). It needs the source
// language, so Diva detects it from the text.
import Foundation
import NaturalLanguage
import Translation

actor Translator {
    struct Failure: Error, CustomStringConvertible {
        var description: String
    }

    private var sessions: [String: TranslationSession] = [:]

    /// `text` translated into `target` ("fr"); text already in the target language stays.
    func translate(_ text: String, to target: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let sourceCode = NLLanguageRecognizer.dominantLanguage(for: trimmed)?.rawValue ?? "en"
        if sourceCode.prefix(2) == target.prefix(2) { return trimmed }
        let source = Locale.Language(identifier: sourceCode)
        let to = Locale.Language(identifier: target)
        let key = "\(sourceCode)>\(target)"
        if sessions[key] == nil {
            let status = await LanguageAvailability().status(from: source, to: to)
            guard status == .installed else {
                throw Failure(description: "\(sourceCode) to \(target) is \(status == .supported ? "not installed (add it in System Settings → General → Language & Region → Translation Languages)" : "not supported")")
            }
            sessions[key] = TranslationSession(installedSource: source, target: to)
        }
        guard let session = sessions[key] else { throw Failure(description: "no session") }
        return try await session.translate(trimmed).targetText
    }
}
