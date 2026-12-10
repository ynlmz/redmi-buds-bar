import XCTest
@testable import BudsProtocol

final class EqualizerEditingSessionTests: XCTestCase {
    func testLiveEditAndResetRestoreOpeningCurveNotIntermediateReadback() {
        let original = CustomEqualizerPreset.rock.curve
        var session = EqualizerEditingSession(original: .custom(original), isLive: true)
        XCTAssertNil(session.requestedTarget)
        XCTAssertFalse(session.canReset)
        XCTAssertNil(session.changeGain(original.gains[0], at: 0))
        XCTAssertEqual(session.changeGain(6, at: 0), .custom(original.settingGain(6, at: 0)))
        let latest = original.settingGain(6, at: 0).settingGain(-6, at: 9)
        XCTAssertEqual(session.changeGain(-6, at: 9), .custom(latest))
        XCTAssertTrue(session.canReset)
        XCTAssertEqual(session.reset(), .custom(original))
        XCTAssertEqual(session.curve, original)
        XCTAssertFalse(session.canReset)
    }

    func testFactoryResetReselectsFirmwareEvenIfSlidersReturnToFlat() {
        var session = EqualizerEditingSession(original: .firmware(.treble), isLive: true)
        XCTAssertEqual(session.curve, .flat)
        XCTAssertNil(session.reset())
        _ = session.changeGain(3, at: 0)
        XCTAssertEqual(session.changeGain(0, at: 0), .custom(.flat))
        XCTAssertTrue(session.canReset)
        XCTAssertEqual(session.reset(), .firmware(.treble))
        XCTAssertEqual(session.requestedTarget, .firmware(.treble))
    }

    func testResetRestoresTheSavedPresetIdentity() throws {
        var library = EqualizerPresetLibrary()
        let preset = try library.save("My Rock", curve: CustomEqualizerPreset.rock.curve)
        var session = EqualizerEditingSession(original: .saved(preset), isLive: true)
        _ = session.changeGain(-6, at: 0)
        XCTAssertEqual(session.reset(), .saved(preset))
    }

    func testEditingACopyAndResetNeverRequestDeviceWrites() {
        let original = CustomEqualizerPreset.pop.curve
        var session = EqualizerEditingSession(original: .custom(original), isLive: false)
        XCTAssertNil(session.changeGain(6, at: 0))
        XCTAssertTrue(session.canReset)
        XCTAssertNil(session.reset())
        XCTAssertEqual(session.curve, original)
        XCTAssertNil(session.requestedTarget)
    }
}
