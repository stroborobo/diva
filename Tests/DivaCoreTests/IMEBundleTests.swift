import XCTest

/// The input method's Info.plist and localized names: what macOS needs to
/// list "Diva" with a name.
final class IMEBundleTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testInfoPlistHasTheInputMethodKeys() throws {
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

    /// Both bundles carry the version of the spec snapshot (its `-- version:` line).
    func testBundleVersionsEqualTheSpecsVersion() throws {
        let spec = try String(contentsOf: root.appendingPathComponent("spec/files/Diva - Spec.allium"), encoding: .utf8)
        let line = try XCTUnwrap(spec.split(separator: "\n").first { $0.hasPrefix("-- version:") })
        let version = line.dropFirst("-- version:".count).trimmingCharacters(in: .whitespaces)
        for path in ["Resources/Diva-Info.plist", "Resources/DivaIME-Info.plist"] {
            XCTAssertEqual(try plist(path)["CFBundleShortVersionString"] as? String, version, path)
        }
    }

    func testLocalizedNamesExist() throws {
        for lang in ["en", "de"] {
            let text = try String(contentsOf: root.appendingPathComponent("Resources/\(lang).lproj/InfoPlist.strings"),
                                  encoding: .utf8)
            XCTAssertTrue(text.contains("\"CFBundleDisplayName\" = \"Diva\";"), lang)
        }
    }
}
