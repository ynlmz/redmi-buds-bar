import XCTest
@testable import BudsProtocol

final class MenuBarBluetoothStatusTests: XCTestCase {
    func testRadioAndDeviceCountDetermineTheIcon() {
        XCTAssertEqual(MenuBarBluetoothStatus(powerOn: nil, connectedDeviceCount: 1), .unavailable)
        XCTAssertEqual(MenuBarBluetoothStatus(powerOn: false, connectedDeviceCount: 2), .off)
        XCTAssertEqual(MenuBarBluetoothStatus(powerOn: true, connectedDeviceCount: 0), .on)
        XCTAssertEqual(MenuBarBluetoothStatus(powerOn: true, connectedDeviceCount: 1), .connected)
    }

    func testOnlyARegularClickWithBudsConnectedOpensTheBudsPanel() {
        XCTAssertTrue(MenuBarBluetoothStatus.connected.opensBudsPanel(optionHeld: false, hasConnectedBuds: true))
        XCTAssertFalse(MenuBarBluetoothStatus.connected.opensBudsPanel(optionHeld: true, hasConnectedBuds: true))
        XCTAssertFalse(MenuBarBluetoothStatus.connected.opensBudsPanel(optionHeld: false, hasConnectedBuds: false))
        for status in [MenuBarBluetoothStatus.off, .on, .unavailable] {
            XCTAssertFalse(status.opensBudsPanel(optionHeld: false, hasConnectedBuds: true))
        }
    }
}
