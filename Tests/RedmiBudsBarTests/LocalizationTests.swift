import Foundation
import Testing
@testable import RedmiBudsBar

/// Reads the keys from the source code, so a new string cannot ship without its translations.
@Suite struct LocalizationTests {
    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/RedmiBudsBar")

    private static func usedKeys() throws -> Set<String> {
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pattern = #/\btr\(\s*"((?:[^"\\]|\\.)*)"/#
        var keys: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            keys.formUnion(try String(contentsOf: file, encoding: .utf8).matches(of: pattern).map { String($0.1) })
        }
        return keys
    }

    private static func table(_ language: String) throws -> [String: String] {
        let url = sources.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        return try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
    }

    @Test(arguments: Localizer.supported.sorted())
    func everyStringIsTranslatedWithMatchingPlaceholders(language: String) throws {
        let table = try Self.table(language)
        let keys = try Self.usedKeys()
        #expect(keys.count > 200)
        for key in keys {
            let text = try #require(table[key], "\(language) lacks “\(key)”")
            #expect(!text.isEmpty)
            #expect(Self.placeholders(text) == Self.placeholders(key), "\(language): \(key)")
        }
    }

    @Test func languagesHaveTheSameKeys() throws {
        let english = Set(try Self.table("en").keys)
        for language in Localizer.supported { #expect(Set(try Self.table(language).keys) == english) }
    }

    /// Types in argument order; translations may reorder text with positional placeholders.
    private static func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%(?:\d+\$)?(?:0\d)?(@|d|ld|lX|%)/#).map { String($0.1) }.sorted()
    }
}
