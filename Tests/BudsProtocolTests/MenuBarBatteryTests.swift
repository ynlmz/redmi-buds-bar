import XCTest
@testable import BudsProtocol

final class MenuBarBatteryTests: XCTestCase {
    func testUsesLowerEarbudAndNotTheCase() {
        XCTAssertEqual(BatteryStatus(left: .init(percent: 82, isCharging: false),
                                     right: .init(percent: 37, isCharging: true),
                                     case: .init(percent: 3, isCharging: false)).lowestEarbudPercent, 37)
    }

    func testUsesOneReportedEarbudAndAcceptsZero() {
        XCTAssertEqual(BatteryStatus(right: .init(percent: 0, isCharging: false)).lowestEarbudPercent, 0)
        XCTAssertEqual(BatteryStatus(left: .init(percent: 65, isCharging: false),
                                     right: .init(percent: 127, isCharging: false)).lowestEarbudPercent, 65)
    }

    func testDoesNotSubstituteCaseForUnknownEarbuds() {
        XCTAssertNil(BatteryStatus(case: .init(percent: 99, isCharging: false)).lowestEarbudPercent)
        XCTAssertNil(BatteryStatus().lowestEarbudPercent)
    }
}
