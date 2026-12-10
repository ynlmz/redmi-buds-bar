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
