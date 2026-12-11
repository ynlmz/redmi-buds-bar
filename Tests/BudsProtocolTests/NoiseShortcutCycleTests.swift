import XCTest
@testable import BudsProtocol

final class NoiseShortcutCycleTests: XCTestCase {
    func testAllThreeAdvanceInFixedOrderEvenWhenSelectionAndModelOrdersDiffer() throws {
        let cycle = try XCTUnwrap(NoiseShortcutCycle(selectedModes: [.transparency, .noiseCancelling, .off]))
        let supported: [AmbientSoundMode] = [.transparency, .transparency, .noiseCancelling, .off]
        XCTAssertEqual(cycle.activeModes(supported: supported), [.noiseCancelling, .off, .transparency])
        XCTAssertEqual(cycle.nextMode(after: .noiseCancelling, supported: supported), .off)
        XCTAssertEqual(cycle.nextMode(after: .off, supported: supported), .transparency)
        XCTAssertEqual(cycle.nextMode(after: .transparency, supported: supported), .noiseCancelling)
        XCTAssertNil(cycle.nextMode(after: nil, supported: supported))
    }

    func testSelectionsSkipUnsupportedModesWithoutSilentlyReplacingThem() throws {
        let cycle = try XCTUnwrap(NoiseShortcutCycle(selectedModes: Set(AmbientSoundMode.allCases)))
        let limited: [AmbientSoundMode] = [.noiseCancelling, .transparency]
        XCTAssertEqual(cycle.activeModes(supported: limited), limited)
        XCTAssertEqual(cycle.nextMode(after: .noiseCancelling, supported: limited), .transparency)
        XCTAssertEqual(cycle.nextMode(after: .transparency, supported: limited), .noiseCancelling)
        XCTAssertNil(cycle.nextMode(after: .off, supported: limited))
        XCTAssertNil(cycle.nextMode(after: .transparency, supported: [.transparency, .transparency]))
        XCTAssertNil(cycle.nextMode(after: .transparency, supported: []))
        // Only one of the old selection's modes is available. Don't add a mode silently.
        XCTAssertNil(NoiseShortcutCycle(legacyPair: .transparencyOff)
            .nextMode(after: .transparency, supported: limited))
    }

    func testAllLegacyPairsKeepTheirExactEntryAndSwitchingBehavior() {
        let supported = AmbientSoundMode.allCases
        for legacy in NoiseShortcutPair.allCases {
            let cycle = NoiseShortcutCycle(legacyPair: legacy)
            let unselected = supported.first { !cycle.selectedModes.contains($0) }
            XCTAssertEqual(cycle.selectedModes, [legacy.first, legacy.second])
            XCTAssertEqual(cycle.nextMode(after: unselected, supported: supported), legacy.first)
            XCTAssertEqual(cycle.nextMode(after: legacy.first, supported: supported), legacy.second)
            XCTAssertEqual(cycle.nextMode(after: legacy.second, supported: supported), legacy.first)
        }
    }

    func testCheckboxEditsCannotLeaveFewerThanTwoEffectiveModes() throws {
        let modes = AmbientSoundMode.allCases
        let preferred = NoiseShortcutCycle.default
        XCTAssertNil(NoiseShortcutCycle(selectedModes: []))
        XCTAssertNil(NoiseShortcutCycle(selectedModes: [.off]))
        XCTAssertNil(preferred.setting(.noiseCancelling, selected: false, supported: modes))
        XCTAssertNil(preferred.setting(.transparency, selected: false, supported: modes))
        XCTAssertNil(preferred.setting(.off, selected: true, supported: [.noiseCancelling, .transparency]))
        XCTAssertNil(preferred.setting(.noiseCancelling, selected: true, supported: modes)) // same value

        let three = try XCTUnwrap(preferred.setting(.off, selected: true, supported: modes))
        let pair = try XCTUnwrap(three.setting(.noiseCancelling, selected: false, supported: modes))
        XCTAssertEqual(pair.selectedModes, [.off, .transparency])
        XCTAssertNil(pair.setting(.transparency, selected: false, supported: modes))
    }

    func testExplicitEditCanRepairIncompatibleSelectionWithoutAddingHiddenModes() throws {
        let cycle = NoiseShortcutCycle(legacyPair: .transparencyOff)
        let supported: [AmbientSoundMode] = [.transparency, .noiseCancelling]
        XCTAssertEqual(cycle.activeModes(supported: supported), [.transparency])
        XCTAssertNil(cycle.setting(.transparency, selected: false, supported: supported))
        let repaired = try XCTUnwrap(cycle.setting(.noiseCancelling, selected: true, supported: supported))
        XCTAssertEqual(repaired, .default)
        XCTAssertEqual(cycle.selectedModes, [.off, .transparency])
    }
}
