import BudsProtocol
import Testing
@testable import RedmiBudsBar

@Suite @MainActor struct LowBatteryNotifierTests {
    private func battery(left: Int, right: Int = 80, charging: Bool = false) -> BatteryStatus {
        BatteryStatus(left: .init(percent: left, isCharging: charging), right: .init(percent: right, isCharging: false))
    }

    @Test func warnsOncePerDischargeBelowTheSharedThreshold() {
        var alerts: [LowBatteryNotifier.Alert] = []
        let sut = LowBatteryNotifier(isEnabled: { true }) { alerts.append($0) }
        sut.update(battery(left: BatteryLevel.lowThreshold))
        #expect(alerts.isEmpty)
        sut.update(battery(left: 14))
        sut.update(battery(left: 13))
        #expect(alerts.map(\.body) == [tr("%@ earbud is at %d%%.", tr("Left"), 14)])
        sut.update(battery(left: 40, charging: true))
        sut.update(battery(left: 10))
        #expect(alerts.count == 2)
    }

    @Test func anotherPairHasItsOwnHistory() {
        var alerts = 0
        let sut = LowBatteryNotifier(isEnabled: { true }) { _ in alerts += 1 }
        sut.update(battery(left: 10))
        sut.reset()
        sut.update(battery(left: 10))
        #expect(alerts == 2)
    }

    @Test func enablingTheSettingDoesNotAnnounceAnOldDischarge() {
        var enabled = false, alerts = 0
        let sut = LowBatteryNotifier(isEnabled: { enabled }) { _ in alerts += 1 }
        sut.update(battery(left: 10))
        enabled = true
        sut.update(battery(left: 9))
        #expect(alerts == 0)
    }

    @Test func warningColorAndNotificationUseTheSameRule() {
        #expect(!BatteryLevel(percent: 15, isCharging: false).isLow)
        #expect(BatteryLevel(percent: 14, isCharging: false).isLow)
        #expect(!BatteryLevel(percent: 14, isCharging: true).isLow)
    }
}
