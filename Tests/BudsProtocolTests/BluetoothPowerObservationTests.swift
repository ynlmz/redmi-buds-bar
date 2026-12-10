import BudsProtocol
import XCTest

final class BluetoothPowerObservationTests: XCTestCase {
    func testExplicitEventsReplacePollingEvenWithoutConnectedDevices() {
        for isOn in [true, false] {
            let observation = BluetoothPowerObservation.reported(isOn: isOn)
            XCTAssertFalse(observation.needsFallback)
            let value = observation.resolved {
                XCTFail("A definite callback should not read the legacy controller")
                return nil
            }
            XCTAssertEqual(MenuBarBluetoothStatus(powerOn: value, connectedDeviceCount: 0), isOn ? .on : .off)
        }
    }

    func testFallbackRunsOnlyBeforeAReadingOrWhenEventsAreUnavailable() {
        for observation in [BluetoothPowerObservation.awaitingEvent, .unavailable] {
            XCTAssertTrue(observation.needsFallback)
            XCTAssertEqual(observation.resolved { true }, true)
            XCTAssertEqual(observation.resolved { false }, false)
            XCTAssertNil(observation.resolved { nil })
        }
    }
}
