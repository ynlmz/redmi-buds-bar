import Testing
@testable import BudsProtocol

@Suite struct DeviceReportEdgeCaseTests {
    @Test(arguments: [0xFF, 0x7F, 0x65, 0xE5] as [UInt8])
    func impossibleBatteryLevelsAreNotReadings(raw: UInt8) {
        #expect(BatteryLevel(raw: raw) == nil)
    }

    @Test func boundaryBatteryLevelsRemainReadings() {
        #expect(BatteryLevel(raw: 0x00) == BatteryLevel(percent: 0, isCharging: false))
        #expect(BatteryLevel(raw: 0x64) == BatteryLevel(percent: 100, isCharging: false))
        #expect(BatteryLevel(raw: 0xE4) == BatteryLevel(percent: 100, isCharging: true))
    }

    @Test func deviceInfoWithoutABatteryEntryKeepsTheLastReportedLevels() {
        var state = DeviceState()
        let known = BatteryStatus(left: .init(percent: 80, isCharging: false))
        state.apply(.status([.battery(known)]))
        state.apply(.deviceInfo(DeviceInfo.parse([5, 1, 0x12, 0x34, 0x12, 0x34])))
        #expect(state.firmware == "1.2.3.4")
        #expect(state.battery == known)
        state.apply(.deviceInfo(DeviceInfo.parse([4, 7, 0xFF, 0xFF, 0xFF])))
        #expect(state.battery == BatteryStatus())
    }

    @Test func paddedNamesAreTrimmedAndBlankNamesAreIgnored() {
        let name = Array("Redmi Buds 6 Lite".utf8)
        #expect(DeviceInfo.parse([UInt8(name.count + 3), 0] + name + [0, 0]).name == "Redmi Buds 6 Lite")
        #expect(DeviceInfo.parse([1, 0]).name == nil)
        #expect(DeviceInfo.parse([3, 0, 0, 0]).name == nil)
        #expect(DeviceInfo.parse([3, 0, 0x20, 0x20]).name == nil)
    }

    @Test func modelComesFromWhicheverNameIdentifiesIt() {
        #expect(BudsModel.resolve(names: "My earbuds", "Redmi Buds 6 Lite").id == .buds6Lite)
        #expect(BudsModel.resolve(names: nil, "REDMI Buds 8").id == .buds8)
        // The name reported over the control channel still wins when both are known.
        #expect(BudsModel.resolve(names: "REDMI Buds 8 Active", "REDMI Buds 8").id == .buds8Active)
        #expect(BudsModel.resolve(names: nil, "Redmi Buds 99").id == .generic)
    }
}
