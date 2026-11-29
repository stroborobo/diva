// Probe: Apple's Translation framework without a SwiftUI view (macOS 26):
// TranslationSession(installedSource:target:) and LanguageAvailability.
import Foundation
import NaturalLanguage
import Translation

func main() async {
    let fr = Locale.Language(identifier: "fr")
    let availability = LanguageAvailability()
    for text in ["Hallo Welt, wie geht es dir heute?", "Hello world, how are you doing today?", "Guten Tag"] {
        let detected = NLLanguageRecognizer.dominantLanguage(for: text)
        let source = Locale.Language(identifier: detected?.rawValue ?? "en")
        let status = await availability.status(from: source, to: fr)
        print("text '\(text)' detected \(detected?.rawValue ?? "?") status \(status)")
        guard status == .installed else { continue }
        let start = ContinuousClock.now
        do {
            let session = TranslationSession(installedSource: source, target: fr)
            let r = try await session.translate(text)
            print("  -> '\(r.targetText)' in \(ContinuousClock.now - start)")
            let r2 = try await session.translate(text + " und")
            print("  -> second '\(r2.targetText)' in \(ContinuousClock.now - start)")
        } catch { print("  failed: \(error)") }
    }
}
await main()
