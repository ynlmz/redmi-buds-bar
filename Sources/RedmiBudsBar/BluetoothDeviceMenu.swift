import AppKit
import BudsProtocol
import IOBluetooth

struct BluetoothMenuDevice {
    let id: String
    let name: String
    let connected: Bool
    let supported: Bool

    static func supportsActions(major: UInt32, minor: UInt32, isKnownBuds: Bool) -> Bool {
        // Bluetooth Assigned Numbers: A/V major class 4, peripheral major class 5.
        // An unclassified known Buds model is safe; a peripheral class is never actionable.
        guard major != 5 else { return false }
        return isKnownBuds || (major == 4 && [1, 2, 5, 6, 7].contains(minor))
    }

    static func groups(_ entries: [Self]) -> (connected: [Self], paired: [Self]) {
        let ordered = entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var seen = Set<String>()
        let unique = (ordered.filter(\.connected) + ordered.filter { !$0.connected })
            .filter { seen.insert($0.id).inserted }
        return (unique.filter(\.connected), unique.filter { !$0.connected })
    }
}

@MainActor
final class BluetoothMenuRequests {
    struct Request: Equatable {
        let id: String
        let connect: Bool
    }

    private(set) var pending: Request?
    private(set) var failure: String?

    func begin(_ request: Request, powered: Bool, supported: Bool, connected: Bool) -> Bool {
        guard pending == nil, powered, supported, connected != request.connect else { return false }
        failure = nil
        pending = request
        return true
    }

    func finish(_ request: Request, succeeded: Bool, name: String) {
        guard pending == request else { return }
        pending = nil
        failure = succeeded ? nil : name
    }
}

/// Main-actor menu controller. The framework's async callback confirms link creation;
/// its result does not promise an audio profile or select the Mac's output device.
@MainActor
final class BluetoothDeviceMenu: NSObject {
    private let requests = BluetoothMenuRequests()
    private var receiver: ConnectionReceiver?
    var beforeDisconnect: ((String) -> Void)?
    var allowConnection: ((String) -> Void)?
    var refresh: (() -> Void)?
    var power: (() -> Bool?)?
    var openBuds: (() -> Void)?

    private static func readDevices() -> [(BluetoothMenuDevice, IOBluetoothDevice)] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return devices.compactMap { device in
            guard let id = device.addressString else { return nil }
            let name = device.name ?? tr("Unknown device")
            return (BluetoothMenuDevice(id: id, name: name, connected: device.isConnected(),
                supported: BluetoothMenuDevice.supportsActions(major: UInt32(device.deviceClassMajor),
                    minor: UInt32(device.deviceClassMinor), isKnownBuds: BudsModel.isRedmiBuds(name: name))), device)
        }
    }

    func makeMenu(powered: Bool?, devices: [BluetoothMenuDevice]? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func heading(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        heading(powered.map { $0 ? tr("Bluetooth is on") : tr("Bluetooth is off") } ?? tr("Bluetooth status unavailable"))
        if let failure = requests.failure { heading(tr("Could not change connection for %@.", failure)) }
        if requests.pending != nil { heading(tr("Changing Bluetooth connection…")) }

        let groups = BluetoothMenuDevice.groups(devices ?? Self.readDevices().map(\.0))
        func addDevices(_ rows: [BluetoothMenuDevice], title: String) {
            guard !rows.isEmpty else { return }
            menu.addItem(.separator())
            heading(title)
            for row in rows {
                let item = NSMenuItem(title: row.name, action: nil, keyEquivalent: "")
                let canAct = powered == true && requests.pending == nil && row.supported
                item.isEnabled = canAct
                if canAct {
                    let child = NSMenu()
                    let action = NSMenuItem(title: row.connected ? tr("Disconnect") : tr("Connect"),
                                            action: #selector(changeConnection(_:)), keyEquivalent: "")
                    action.target = self
                    action.representedObject = BluetoothMenuRequests.Request(id: row.id, connect: !row.connected)
                    child.addItem(action)
                    item.submenu = child
                }
                menu.addItem(item)
            }
        }
        addDevices(groups.connected, title: tr("Connected Devices"))
        addDevices(groups.paired, title: tr("Paired Devices"))
        if groups.connected.isEmpty && groups.paired.isEmpty { heading(tr("No paired devices")) }
        menu.addItem(.separator())
        do {
            let item = NSMenuItem(title: tr("Open RedmiBudsBar"), action: #selector(showBuds), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        let settings = NSMenuItem(title: tr("Open Bluetooth Settings"), action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        return menu
    }

    @objc private func showBuds() { openBuds?() }
    @objc private func showSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func changeConnection(_ sender: NSMenuItem) {
        guard let request = sender.representedObject as? BluetoothMenuRequests.Request,
              let (row, device) = Self.readDevices().first(where: { $0.0.id == request.id }),
              requests.begin(request, powered: power?() == true, supported: row.supported,
                             connected: row.connected) else { return }
        if request.connect {
            allowConnection?(request.id)
            let receiver = ConnectionReceiver { [weak self] success in
                onMain { self?.finish(request, success: success, name: row.name) }
            }
            self.receiver = receiver
            // The public IOBluetooth API opens a Classic link; macOS owns profile routing.
            let result = device.openConnection(receiver, withPageTimeout: 0x2000, authenticationRequired: true)
            if result != kIOReturnSuccess { finish(request, success: false, name: row.name) }
        } else {
            beforeDisconnect?(request.id)
            let result = device.closeConnection()
            if result != kIOReturnSuccess { allowConnection?(request.id) }
            finish(request, success: result == kIOReturnSuccess, name: row.name)
        }
    }

    private func finish(_ request: BluetoothMenuRequests.Request, success: Bool, name: String) {
        requests.finish(request, succeeded: success, name: name)
        receiver = nil
        refresh?()
    }
}

/// IOBluetooth's public asynchronous connection callback target.
private final class ConnectionReceiver: NSObject {
    let finish: (Bool) -> Void
    init(_ finish: @escaping (Bool) -> Void) { self.finish = finish }
    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) { finish(status == kIOReturnSuccess) }
}
