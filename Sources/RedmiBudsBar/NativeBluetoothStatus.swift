import AppKit
import BudsProtocol
import IOBluetooth

/// Reads the Mac's radio and paired devices directly. No scanning or shell commands.
@MainActor
final class NativeBluetoothStatus: NSObject {
    struct Device: Equatable {
        let name: String?
        let isBuds: Bool
    }

    struct Snapshot: Equatable {
        var powerOn: Bool?
        var devices: [Device] = []

        var status: MenuBarBluetoothStatus {
            MenuBarBluetoothStatus(powerOn: powerOn, connectedDeviceCount: devices.count)
        }

        var hasConnectedBuds: Bool { devices.contains(where: \.isBuds) }
    }

    private(set) var snapshot = Snapshot()
    var didChange: (() -> Void)?

    private var timer: Timer?
    private var wakeObserver: Any?
    private var connectObserver: IOBluetoothUserNotification?
    private var disconnectObservers: [String: IOBluetoothUserNotification] = [:]

    func start() {
        guard timer == nil else { return }
        connectObserver = IOBluetoothDevice.register(forConnectNotifications: self,
                                                     selector: #selector(deviceDidChange(_:device:)))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        connectObserver?.unregister()
        connectObserver = nil
        disconnectObservers.values.forEach { $0.unregister() }
        disconnectObservers.removeAll()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func refresh() {
        guard timer != nil else { return }
        let power = IOBluetoothHostController.default()?.powerState
        let poweredOn: Bool?
        switch power?.rawValue {
        case 0: poweredOn = false
        case 1: poweredOn = true
        default: poweredOn = nil
        }
        let connected: [IOBluetoothDevice] = poweredOn == true
            ? ((IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []).filter { $0.isConnected() }
            : []
        let addresses = Set(connected.compactMap(\.addressString))
        for address in Array(disconnectObservers.keys) where !addresses.contains(address) {
            disconnectObservers.removeValue(forKey: address)?.unregister()
        }
        for device in connected {
            guard let address = device.addressString, disconnectObservers[address] == nil else { continue }
            disconnectObservers[address] = device.register(forDisconnectNotification: self,
                                                            selector: #selector(deviceDidChange(_:device:)))
        }
        let sorted = connected.sorted { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending }
        let next = Snapshot(powerOn: poweredOn, devices: sorted.map {
            Device(name: $0.name, isBuds: $0.name.map(BudsModel.isRedmiBuds(name:)) ?? false)
        })
        guard next != snapshot else { return }
        snapshot = next
        didChange?()
    }

    @objc nonisolated private func deviceDidChange(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        Task { @MainActor [weak self] in self?.refresh() }
    }
}
