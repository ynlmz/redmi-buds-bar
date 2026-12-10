import AppKit
import BudsProtocol
import IOBluetooth
import Observation

struct BluetoothMenuDevice: Equatable, Identifiable {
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
@Observable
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
@Observable
final class BluetoothDeviceMenu {
    let requests = BluetoothMenuRequests()
    let powerControl = BluetoothPowerControl()
    var readPowerOnce: (() -> Bool?)?
    var helperAvailable: Bool { Blueutil.executable() != nil }

    func changePower(_ on: Bool) {
        powerControl.request(on, current: powered,
            permitted: UserDefaults.standard.bool(forKey: Blueutil.preferenceKey) && helperAvailable && requests.pending == nil,
            run: Blueutil.setPower, readOnce: { [weak self] in self?.readPowerOnce?() })
    }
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

    private(set) var devices: [BluetoothMenuDevice] = []
    private(set) var powered: Bool?

    func update() {
        let next = Self.readDevices().map(\.0)
        if devices != next { devices = next }
        updatePower()
    }

    func updatePower() {
        powered = power?()
        powerControl.observe(powered)
    }

    func showBuds() { openBuds?() }
    func showSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    func changeConnection(_ request: BluetoothMenuRequests.Request) {
        guard powerControl.target == nil, let (row, device) = Self.readDevices().first(where: { $0.0.id == request.id }),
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
        update()
    }
}

/// IOBluetooth's public asynchronous connection callback target.
private final class ConnectionReceiver: NSObject {
    let finish: (Bool) -> Void
    init(_ finish: @escaping (Bool) -> Void) { self.finish = finish }
    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) { finish(status == kIOReturnSuccess) }
}
