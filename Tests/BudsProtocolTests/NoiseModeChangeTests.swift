import XCTest
@testable import BudsProtocol

final class NoiseModeChangeTests: XCTestCase {
    func testWaitsForRequestedModeInsteadOfStaleOrMissingSnapshots() {
        var change = NoiseModeChange.idle
        XCTAssertTrue(change.begin(.noiseCancelling, current: .off))
        XCTAssertFalse(change.begin(.transparency, current: .off))
        XCTAssertFalse(change.confirm(nil))
        XCTAssertFalse(change.confirm(.off))
        XCTAssertEqual(change.pending, .noiseCancelling)
        XCTAssertTrue(change.confirm(.noiseCancelling))
        change.expire()
        XCTAssertEqual(change, .idle)
    }

    func testGlobalShortcutAlternatesWithoutCyclingThroughOff() {
        let modes = AmbientSoundMode.allCases
        XCTAssertEqual(NoiseModeChange.shortcutTarget(current: .off, supported: modes), .noiseCancelling)
        XCTAssertEqual(NoiseModeChange.shortcutTarget(current: .noiseCancelling, supported: modes), .transparency)
        XCTAssertEqual(NoiseModeChange.shortcutTarget(current: .transparency, supported: modes), .noiseCancelling)
        XCTAssertNil(NoiseModeChange.shortcutTarget(current: nil, supported: modes))
        XCTAssertNil(NoiseModeChange.shortcutTarget(current: .off, supported: [.off, .noiseCancelling]))
    }

    func testAvailableShortcutPairsHaveTwoDistinctSupportedModesInStableOrder() {
        let all = AmbientSoundMode.allCases
        XCTAssertEqual(NoiseShortcutPair.available(for: all), [.noiseCancellingTransparency, .noiseCancellingOff, .transparencyOff])
        XCTAssertEqual(NoiseShortcutPair.available(for: [.off, .noiseCancelling]), [.noiseCancellingOff])
        XCTAssertEqual(NoiseShortcutPair.available(for: [.off, .transparency]), [.transparencyOff])
        XCTAssertEqual(NoiseShortcutPair.available(for: [.off, .off]), [])
        XCTAssertEqual(NoiseShortcutPair.available(for: BudsModel.resolve(name: "Redmi Buds 6 Active").ambientSoundModes), [])
        XCTAssertEqual(NoiseShortcutPair.available(for: BudsModel.resolve(name: "Redmi Buds 6 Lite").ambientSoundModes),
                       NoiseShortcutPair.allCases)
        for pair in NoiseShortcutPair.allCases {
            XCTAssertNotEqual(pair.first, pair.second)
            XCTAssertEqual(NoiseShortcutPair(rawValue: pair.rawValue), pair)
        }
    }

    func testCustomShortcutPairsAlternateAndEnterFromTheSupportedThirdMode() {
        let all = AmbientSoundMode.allCases
        for pair in NoiseShortcutPair.allCases {
            let third = all.first { $0 != pair.first && $0 != pair.second }
            XCTAssertEqual(NoiseModeChange.shortcutTarget(current: pair.first, supported: all, between: pair), pair.second)
            XCTAssertEqual(NoiseModeChange.shortcutTarget(current: pair.second, supported: all, between: pair), pair.first)
            XCTAssertEqual(NoiseModeChange.shortcutTarget(current: third, supported: all, between: pair), pair.first)
            XCTAssertNil(NoiseModeChange.shortcutTarget(current: nil, supported: all, between: pair))
            XCTAssertNil(NoiseModeChange.shortcutTarget(current: third, supported: [pair.first, pair.second], between: pair))
            XCTAssertNil(NoiseModeChange.shortcutTarget(current: pair.first, supported: [pair.first], between: pair))
        }
    }

    func testTimeoutAllowsRetryWithoutAcceptingStaleReport() {
        var change = NoiseModeChange.idle
        XCTAssertFalse(change.begin(.off, current: .off))
        XCTAssertTrue(change.begin(.transparency, current: .off))
        change.expire()
        XCTAssertEqual(change, .failed)
        XCTAssertTrue(change.begin(.noiseCancelling, current: .off))
        XCTAssertFalse(change.confirm(.transparency))
        XCTAssertTrue(change.confirm(.noiseCancelling))
    }
}
