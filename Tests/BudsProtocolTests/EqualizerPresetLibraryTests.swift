import Foundation
import XCTest
@testable import BudsProtocol

final class EqualizerPresetLibraryTests: XCTestCase {
    func testGenrePresetsMatchTheDocumentedBandSettings() {
        XCTAssertEqual(CustomEqualizerPreset.genrePresets, [.rock, .pop, .acoustic, .electronic])
        XCTAssertEqual(CustomEqualizerPreset.rock.curve.gains, [2, 2, 1, 0, 0, 1, 2, 2, 2, 3])
        XCTAssertEqual(CustomEqualizerPreset.pop.curve.gains, [0, 0, 1, 2, 2, 1, 0, 0, -1, -1])
        XCTAssertEqual(CustomEqualizerPreset.acoustic.curve.gains, [1, 1, 0, 0, 0, 1, 1, 0, 0, -1])
        XCTAssertEqual(CustomEqualizerPreset.electronic.curve.gains, [3, 1, 0, 1, 1, 2, 2, 1, 1, 1])
    }

    func testEditingAndSavingACopyPersistsWithoutChangingIncludedPreset() throws {
        var library = EqualizerPresetLibrary()
        let genre = CustomEqualizerPreset.rock.curve
        let originalGains = genre.gains
        let custom = genre.settingGain(-6, at: 6)
        let saved = try library.save("  My Rock  ", curve: custom)
        let reloaded = try EqualizerPresetLibrary(data: library.encoded())
        XCTAssertEqual(reloaded.presets, [saved])
        XCTAssertEqual(saved.name, "My Rock")
        XCTAssertEqual(saved.curve.gains[6], -6)
        XCTAssertEqual(CustomEqualizerPreset.rock.curve.gains, originalGains)
        XCTAssertEqual(reloaded.matching(custom, preferredID: nil), saved)
    }

    func testInvalidAndDuplicateNamesDontOverwriteSavedPresets() throws {
        var library = EqualizerPresetLibrary()
        let saved = try library.save("My Pop", curve: CustomEqualizerPreset.pop.curve)
        for name in ["", "  ", String(repeating: "x", count: 41), "line\nbreak"] {
            XCTAssertThrowsError(try library.save(name, curve: .flat)) {
                XCTAssertEqual($0 as? EqualizerPresetLibrary.NameError, .invalid)
            }
        }
        XCTAssertThrowsError(try library.save("MY POP", curve: .flat)) {
            XCTAssertEqual($0 as? EqualizerPresetLibrary.NameError, .alreadyUsed)
        }
        XCTAssertEqual(library.presets, [saved])
    }

    func testDeviceCurveAloneDoesNotChooseBetweenCopies() throws {
        var library = EqualizerPresetLibrary()
        let rock = CustomEqualizerPreset.rock.curve
        let copy = try library.save("Rock copy", curve: rock)
        XCTAssertNil(library.matching(rock, preferredID: nil))
        XCTAssertEqual(library.matching(rock, preferredID: copy.id), copy)

        let edited = rock.settingGain(3, at: 0)
        _ = try library.save("First", curve: edited)
        let second = try library.save("Second", curve: edited)
        XCTAssertNil(library.matching(edited, preferredID: nil))
        XCTAssertEqual(library.matching(edited, preferredID: second.id), second)
        XCTAssertNil(library.matching(.flat, preferredID: second.id))
    }
}
