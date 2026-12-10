import XCTest
import BudsProtocol

final class ReconnectBackoffTests: XCTestCase {
    func testMissesBackOffToTwoMinuteCeiling() {
        var retry = ReconnectBackoff()
        XCTAssertEqual((0..<7).map { _ in retry.nextDelay() }, [15, 30, 60, 120, 120, 120, 120])
    }

    func testResetAfterActivityRestartsAtFifteenSeconds() {
        var retry = ReconnectBackoff()
        for _ in 0..<6 { _ = retry.nextDelay() }
        retry.reset()
        XCTAssertEqual(retry.nextDelay(), 15)
        XCTAssertEqual(retry.nextDelay(), 30)
    }
}
