import XCTest
@testable import BudsProtocol

final class DeviceStateTests: XCTestCase {
    func testAppliesDeviceInfoAndStatus() {
        var state = DeviceState()
        var session = BudsSession()
        for frame in [Fixture.deviceInfoResponse, Fixture.statusNotify2, Fixture.ancNotify] {
            for event in session.receive(hex(frame)).events { state.apply(event) }
        }
        XCTAssertEqual(state.name, "REDMI Buds 8")
        XCTAssertEqual(state.battery.left, BatteryLevel(percent: 95, isCharging: false))
        XCTAssertEqual(state.battery.right, BatteryLevel(percent: 94, isCharging: false))
        // 0xFF in the case byte means "not reported" (case closed or out of range); it replaces the old value.
        XCTAssertNil(state.battery.case)
        XCTAssertEqual(state.noiseMode, .off)
    }

    func testConfigUpdatesPopulateSettings() {
        var state = DeviceState()
        state.apply(.config([
            .equalizerPreset(.voice), .autoAnswer(true), .doubleConnection(false),
            .adaptiveNoiseCancelling(true), .adaptiveSound(false),
            .noiseCancellingStrength(.light), .transparencyStrength(.ambient),
        ]))
        XCTAssertEqual(state.equalizerPreset, .voice)
        XCTAssertEqual(state.autoAnswer, true)
        XCTAssertEqual(state.doubleConnection, false)
        XCTAssertEqual(state.adaptiveNoiseCancelling, true)
        XCTAssertEqual(state.adaptiveSound, false)
        XCTAssertEqual(state.noiseCancellingStrength, .light)
        XCTAssertEqual(state.transparencyStrength, .ambient)
    }

    func testNoiseModeNotificationUpdatesModeAndStrength() {
        var state = DeviceState()
        state.apply(.config([.noiseModeChanged(mode: .noiseCancelling, strength: 2)]))
        XCTAssertEqual(state.noiseMode, .noiseCancelling)
        XCTAssertEqual(state.noiseCancellingStrength, .deep)
        state.apply(.config([.noiseModeChanged(mode: .transparency, strength: 1)]))
        XCTAssertEqual(state.noiseMode, .transparency)
        XCTAssertEqual(state.transparencyStrength, .voice)
    }

    func testLiteWaitsForActiveModeEvenAfterTargetNotification() {
        var state = DeviceState()
        state.apply(.runInfo(RunInfo(noiseMode: .noiseCancelling)), model: .buds6Lite)
        for mode in [AmbientSoundMode.off, .transparency, .noiseCancelling] {
            let before = state.noiseMode
            var change = NoiseModeChange.idle
            XCTAssertTrue(change.begin(mode, current: before))
            state.apply(.config([.noiseModeChanged(mode: mode, strength: 0)]), model: .buds6Lite)
            state.apply(.status([.noiseMode(mode)]), model: .buds6Lite)
            XCTAssertEqual(state.noiseMode, before)
            XCTAssertFalse(change.confirm(state.noiseMode))
            state.apply(.runInfo(RunInfo(noiseMode: mode)), model: .buds6Lite)
            XCTAssertEqual(state.noiseMode, mode)
            XCTAssertTrue(change.confirm(state.noiseMode))
        }
    }

    func testLiteCaseIndicatorFollowsBothChargingFlagsNotPositionBits() {
        var state = DeviceState()
        state.apply(.config([.earbudsPosition(EarbudsPositionFlags(rawValue: 0x0C))]), model: .buds6Lite)
        let cases: [(UInt8, UInt8, Bool)] = [
            (0x61, 0x63, false), (0xE1, 0x63, false), (0xE1, 0xFF, false), (0xE1, 0xE3, true),
            (0xE4, 0xE4, true), (0x61, 0x63, false),
        ]
        for (left, right, inCase) in cases {
            state.apply(.status([.battery(BatteryStatus(bytes: [left, right, 0xFF][...]))]), model: .buds6Lite)
            XCTAssertEqual(state.bothEarbudsInCase(for: .buds6Lite), inCase)
        }
    }

    func testPartialRunInfoPreservesKnownModeButUnknownActiveModeInvalidatesIt() {
        var state = DeviceState()
        state.apply(.runInfo(RunInfo(noiseMode: .transparency)), model: .buds6Lite)
        state.apply(.runInfo(RunInfo.parse([2, 10, 0])), model: .buds6Lite)
        XCTAssertEqual(state.noiseMode, .transparency)
        let unknown = RunInfo.parse([2, 9, 0xff])
        XCTAssertTrue(unknown.hasNoiseModeReport)
        state.apply(.runInfo(unknown), model: .buds6Lite)
        XCTAssertNil(state.noiseMode)

        state.apply(.status([.noiseMode(.noiseCancelling)]))
        XCTAssertEqual(state.noiseMode, .noiseCancelling)
        state.apply(.status([.noiseMode(nil)]), model: .buds6Lite)
        state.apply(.config([.noiseModeChanged(mode: nil, strength: 0)]), model: .buds6Lite)
        XCTAssertEqual(state.noiseMode, .noiseCancelling) // those aren't authoritative on the Lite
        state.apply(.config([.noiseModeChanged(mode: nil, strength: 0)]))
        XCTAssertNil(state.noiseMode)
    }

    func testRunInfoPopulatesWearingDetection() {
        var state = DeviceState()
        state.apply(.runInfo(RunInfo(noiseMode: .transparency, wearingDetectionEnabled: true)))
        XCTAssertEqual(state.noiseMode, .transparency)
        XCTAssertEqual(state.wearingDetection, true)
    }
}

final class DeviceStatePhase2Tests: XCTestCase {
    func testCaseBatteryIsReplacedByLaterReports() {
        var state = DeviceState()
        state.apply(.status([.battery(BatteryStatus(left: .init(percent: 90, isCharging: false),
                                                    right: .init(percent: 91, isCharging: false),
                                                    case: .init(percent: 50, isCharging: true)))]))
        XCTAssertEqual(state.battery.case, BatteryLevel(percent: 50, isCharging: true))
        state.apply(.status([.battery(BatteryStatus(left: .init(percent: 90, isCharging: false), right: nil, case: nil))]))
        XCTAssertNil(state.battery.case)
        XCTAssertNil(state.battery.right)
    }

    func testEqualizerCurveConfigPopulatesState() {
        var state = DeviceState()
        let codes = EqualizerCurve.bassBoostGains.map { EqualizerCurve.levelCode(for: $0) }
        state.apply(.config([.equalizerCurve(levels: codes)]))
        XCTAssertEqual(state.equalizerCurve?.gains, EqualizerCurve.bassBoostGains)
    }

    func testShortEqualizerCurveIsIgnored() {
        var state = DeviceState()
        state.apply(.config([.equalizerCurve(levels: [0, 1, 2])]))
        XCTAssertNil(state.equalizerCurve)
    }

    func testPositionAndWearingDetectionConfig() {
        var state = DeviceState()
        state.apply(.config([.earbudsPosition(EarbudsPositionFlags(rawValue: 0x0c)), .wearingDetection(true)]))
        XCTAssertEqual(state.position?.rawValue, 0x0c)
        XCTAssertEqual(state.wearingDetection, true)
    }
}
