import AppKit
import BudsProtocol
@preconcurrency import CoreBluetooth
import IOBluetooth

/// Reads the Mac's radio and paired devices directly. No scanning or shell commands.
@MainActor
final class NativeBluetoothStatus: NSObject, CBCentralManagerDelegate {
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

    /// Reported instead of the Mac's real state, for `--demo`.
    private let simulated: Snapshot?
    private var isRunning = false
    private var powerManager: CBCentralManager?
    private var powerObservation = BluetoothPowerObservation.awaitingEvent
    private var fallbackTimer: Timer?
    private var wakeObserver: Any?
    private var connectObserver: IOBluetoothUserNotification?
    private var disconnectObservers: [String: IOBluetoothUserNotification] = [:]

    init(simulated: Snapshot? = nil) {
        self.simulated = simulated
    }

    func start() {
        if let simulated { snapshot = simulated; return }
        guard !isRunning else { return }
        isRunning = true
        connectObserver = IOBluetoothDevice.register(forConnectNotifications: self,
                                                     selector: #selector(deviceDidChange(_:device:)))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Subscribe to the radio state only. We never scan, advertise, or create a Core Bluetooth connection.
        powerManager = CBCentralManager(delegate: self, queue: .main,
                                         options: [CBCentralManagerOptionShowPowerAlertKey: false])
        updateFallbackTimer()
        refresh()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        powerManager?.delegate = nil
        powerManager = nil
        powerObservation = .awaitingEvent
        connectObserver?.unregister()
        connectObserver = nil
        disconnectObservers.values.forEach { $0.unregister() }
        disconnectObservers.removeAll()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    private func updateFallbackTimer() {
        guard isRunning, powerObservation.needsFallback else {
            fallbackTimer?.invalidate()
            fallbackTimer = nil
            return
        }
        guard fallbackTimer == nil else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.powerObservation.needsFallback else { return }
                self.refresh()
            }
        }
        timer.tolerance = 3
        fallbackTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let power: BluetoothPowerObservation
        switch central.state {
        case .poweredOn: power = .reported(isOn: true)
        case .poweredOff: power = .reported(isOn: false)
        default: power = .unavailable
        }
        let managerID = ObjectIdentifier(central)
        Task { @MainActor [weak self] in
            guard let self, self.isRunning, let manager = self.powerManager,
                  ObjectIdentifier(manager) == managerID else { return }
            self.handlePowerEvent(power)
        }
    }

    private func handlePowerEvent(_ power: BluetoothPowerObservation) {
        guard powerObservation != power else { refresh(); return }
        powerObservation = power
        updateFallbackTimer()
        if case .reported(let isOn) = power {
            Log.app.info("Bluetooth power event: \(isOn ? "on" : "off", privacy: .public); periodic power check disabled")
        } else {
            Log.app.info("Bluetooth power events unavailable; using the 30-second fallback")
        }
        refresh()
    }

    private func legacyPowerState() -> Bool? {
        switch IOBluetoothHostController.default()?.powerState.rawValue {
        case 0: false
        case 1: true
        default: nil
        }
    }

    /// Single explicit fallback after a manual power request. Publish the actual
    /// controller value rather than treating helper exit status as confirmation.
    func confirmManualPowerOnce() -> Bool? {
        if let simulated { return simulated.powerOn }
        guard let actual = legacyPowerState() else { return nil }
        refresh(powerOverride: actual)
        return actual
    }

    func refresh() { refresh(powerOverride: nil) }

    private func refresh(powerOverride: Bool?) {
        guard isRunning else { return }
        let poweredOn = powerOverride ?? powerObservation.resolved(using: legacyPowerState)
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
