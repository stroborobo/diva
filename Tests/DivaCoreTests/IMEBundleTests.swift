import XCTest

/// The input method's Info.plist and localized names: what macOS needs to
/// list "Diva" with a name. Same keys as the working ime-spike, plus names.
final class IMEBundleTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testInfoPlistHasTheSpikesInputMethodKeys() throws {
        let diva = try plist("Resources/DivaIME-Info.plist")
        for key in ["CFBundleIdentifier", "CFBundleName", "CFBundleDisplayName", "CFBundleExecutable",
                    "InputMethodConnectionName", "InputMethodServerControllerClass", "TISIntendedLanguage",
                    "tsInputMethodCharacterRepertoireKey", "tsInputMethodIconFileKey", "LSBackgroundOnly"] {
            XCTAssertNotNil(diva[key], key)
        }
        XCTAssertEqual(diva["CFBundleName"] as? String, "Diva")
    }

    func testVersionTemplateIsADottedNumber() throws {
        XCTAssertEqual(try plist("Resources/DivaIME-Info.plist")["CFBundleVersion"] as? String, "__BUILD__")
        XCTAssertTrue(try String(contentsOf: root.appendingPathComponent("Makefile"), encoding: .utf8)
            .contains("date +%y%m%d.%H%M"))
    }

    func testLocalizedNamesExist() throws {
        for lang in ["en", "de"] {
            let text = try String(contentsOf: root.appendingPathComponent("Resources/\(lang).lproj/InfoPlist.strings"),
                                  encoding: .utf8)
            XCTAssertTrue(text.contains("\"CFBundleDisplayName\" = \"Diva\";"), lang)
        }
    }
}
