import Testing
@testable import RedmiBudsBar

@Test func groupsBluetoothDevicesConnectedFirstAndDeduplicatesByAddress() {
    func device(_ id: String, _ name: String, _ connected: Bool) -> BluetoothMenuDevice {
        BluetoothMenuDevice(id: id, name: name, connected: connected, supported: false)
    }
    let groups = BluetoothMenuDevice.groups([device("3","Keyboard",false), device("1","Buds",true),
        device("1","Buds",false), device("4","Speakers",false), device("2","Mouse",true)])
    #expect(groups.connected.map(\.name) == ["Buds", "Mouse"])
    #expect(groups.paired.map(\.name) == ["Keyboard", "Speakers"])
}

@Test func onlyKnownBudsAndSpecificClassicAudioClassesCanBeManaged() {
    #expect(BluetoothMenuDevice.supportsActions(major: 4, minor: 6, isKnownBuds: false))
    #expect(BluetoothMenuDevice.supportsActions(major: 4, minor: 5, isKnownBuds: false))
    #expect(BluetoothMenuDevice.supportsActions(major: 0, minor: 0, isKnownBuds: true))
    #expect(!BluetoothMenuDevice.supportsActions(major: 5, minor: 0, isKnownBuds: true))
    #expect(!BluetoothMenuDevice.supportsActions(major: 4, minor: 4, isKnownBuds: false))
    #expect(!BluetoothMenuDevice.supportsActions(major: 0, minor: 0, isKnownBuds: false))
}

@Test @MainActor func requestLocksWhilePendingAndOnlyMatchingCallbackClearsIt() {
    let requests = BluetoothMenuRequests()
    let a = BluetoothMenuRequests.Request(id: "a", connect: true)
    let b = BluetoothMenuRequests.Request(id: "b", connect: false)
    #expect(!requests.begin(a, powered: false, supported: true, connected: false))
    #expect(!requests.begin(b, powered: true, supported: false, connected: true))
    #expect(!requests.begin(a, powered: true, supported: true, connected: true))
    #expect(requests.begin(a, powered: true, supported: true, connected: false))
    #expect(!requests.begin(b, powered: true, supported: true, connected: true))
    requests.finish(b, succeeded: false, name: "B")
    #expect(requests.pending == a && requests.failure == nil)
    requests.finish(a, succeeded: false, name: "A")
    #expect(requests.pending == nil && requests.failure == "A")
    #expect(requests.begin(b, powered: true, supported: true, connected: true))
    requests.finish(b, succeeded: true, name: "B")
    #expect(requests.pending == nil && requests.failure == nil)
}

@Test @MainActor func createsNativeMenuWithOnlySupportedAudioActions() {
    let controller = BluetoothDeviceMenu()
    let rows = [
        BluetoothMenuDevice(id: "1", name: "Buds", connected: true, supported: true),
        BluetoothMenuDevice(id: "2", name: "Keyboard", connected: true, supported: false),
        BluetoothMenuDevice(id: "3", name: "Speakers", connected: false, supported: true),
    ]
    let menu = controller.makeMenu(powered: true, devices: rows)
    let items = menu.items.filter { !$0.isSeparatorItem }
    #expect(items[2].title == "Buds")
    #expect(items[2].submenu?.items.count == 1)
    #expect(items[3].title == "Keyboard" && !items[3].isEnabled && items[3].submenu == nil)
    #expect(items[5].title == "Speakers")
    #expect(items[5].submenu?.items.count == 1)
    let disabled = controller.makeMenu(powered: false, devices: rows)
    #expect(disabled.items.allSatisfy { $0.submenu == nil })
}
