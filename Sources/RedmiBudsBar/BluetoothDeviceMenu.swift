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
        // Accept supported A/V classes, or a recognized earbuds model reported as
        // unclassified. A friendly name never turns a phone, keyboard or mouse into headphones.
        if major == 4 { return [1, 2, 5, 6, 7].contains(minor) || (minor == 0 && isKnownBuds) }
        return (major == 0 || major == 31) && isKnownBuds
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
    let shortcutTargets: DeviceShortcutTargets
    let requests = BluetoothMenuRequests()
    let availability: BluetoothMenuAvailability
    private var panelVisible = false
    private let connectionTimeout: Duration
    private let pairedEndpoints: @MainActor () -> [PairedAudioEndpoint]
    let powerControl = BluetoothPowerControl()
    var readPowerOnce: (() -> Bool?)?
    private let powerOptIn: () -> Bool
    private let hasPowerHelper: () -> Bool
    private let runPower: (Bool) async -> Bool
    var helperAvailable: Bool { hasPowerHelper() }
    var powerShortcutsAvailable: Bool { powerOptIn() && helperAvailable }

    init(powerOptIn: @escaping () -> Bool = { UserDefaults.standard.bool(forKey: Blueutil.preferenceKey) },
         hasPowerHelper: @escaping () -> Bool = { Blueutil.executable() != nil },
         runPower: @escaping (Bool) async -> Bool = Blueutil.setPower,
         defaults: UserDefaults = .standard,
         connectionTimeout: Duration = .seconds(12),
         availability: BluetoothMenuAvailability? = nil,
         pairedEndpoints: @escaping @MainActor () -> [PairedAudioEndpoint] = { PairedAudioEndpoint.systemInventory() }) {
        self.shortcutTargets = DeviceShortcutTargets(defaults: defaults)
        self.pairedEndpoints = pairedEndpoints
        self.availability = availability ?? BluetoothMenuAvailability()
        self.connectionTimeout = connectionTimeout
        self.powerOptIn = powerOptIn
        self.hasPowerHelper = hasPowerHelper
        self.runPower = runPower
    }

    private func requestPower(_ on: Bool, current: Bool?, completion: ((BluetoothPowerControl.Failure?) -> Void)? = nil) {
        availability.forgetDisconnect()
        availability.stop()
        powerControl.request(on, current: current,
            permitted: powerShortcutsAvailable && requests.pending == nil,
            run: runPower, readOnce: { [weak self] in self?.readPowerOnce?() }, completion: { [weak self] failure in
                self?.updateAvailability()
                completion?(failure)
            })
    }

    func changePower(_ on: Bool) { requestPower(on, current: powered) }

    func performPowerShortcut(_ action: ShortcutAction, feedback: @escaping (String) -> Void) {
        guard action.isPowerAction else { return }
        guard powerShortcutsAvailable else { feedback(tr("Bluetooth power shortcuts unavailable")); return }
        guard requests.pending == nil, powerControl.target == nil else { return }
        // A shortcut works with either icon style. Read once on a deliberate press,
        // not on a timer: the menu-bar power observer may be stopped in earbuds mode.
        guard let current = readPowerOnce?(), let desired = action.desiredPower(current: current) else {
            feedback(tr("Bluetooth status unavailable")); return
        }
        let confirmed = desired ? tr("Bluetooth is on") : tr("Bluetooth is off")
        guard current != desired else { feedback(confirmed); return }
        requestPower(desired, current: current) { failure in
            switch failure {
            case nil: feedback(confirmed)
            case .helper: feedback(tr("Bluetooth power command failed. Use Bluetooth Settings."))
            case .notConfirmed: feedback(tr("The Mac did not confirm the change. Check Bluetooth Settings."))
            }
        }
    }

    private var receiver: ConnectionReceiver?
    private var deadline: Task<Void, Never>?
    // The framework may still message its delegate after our UI deadline. Keep at
    // most one inert relay per affected device, rather than leaking one per retry.
    private var recoveryRelays: [String: ConnectionReceiver] = [:]
    var beforeDisconnect: ((String) -> Void)?
    var allowConnection: ((String) -> Void)?
    var refresh: (() -> Void)?
    var power: (() -> Bool?)?
    var openBuds: (() -> Void)?

    private(set) var devices: [BluetoothMenuDevice] = []
    private(set) var powered: Bool?

    func panelDidOpen() {
        guard !panelVisible else { return }
        panelVisible = true
        update()
    }

    func panelDidClose() {
        panelVisible = false
        availability.stop()
    }

    enum RowAction: Equatable {
        case connect, disconnect, reconnect

        var title: String {
            switch self {
            case .connect: tr("Connect")
            case .disconnect: tr("Disconnect")
            case .reconnect: tr("Reconnect")
            }
        }
    }

    func action(for device: BluetoothMenuDevice) -> RowAction? {
        guard device.supported else { return nil }
        if device.connected { return .disconnect }
        guard panelVisible, powered == true, powerControl.target == nil else { return nil }
        if availability.responded(device.id) { return .connect }
        return availability.canReconnect(device.id) ? .reconnect : nil
    }

    private func updateAvailability() {
        guard panelVisible, powered == true, powerControl.target == nil, requests.pending == nil else {
            availability.stop()
            return
        }
        // Never probe another device by name or guess between conflicting rows.
        let unique = Dictionary(grouping: devices, by: \.id)
        let targets = devices.filter { !$0.connected && $0.supported && unique[$0.id]?.count == 1 }
            .sorted { first, second in
                let firstBuds = BudsModel.isRedmiBuds(name: first.name)
                let secondBuds = BudsModel.isRedmiBuds(name: second.name)
                return firstBuds != secondBuds ? firstBuds : first.id < second.id
            }
        availability.observe(targets.map(\.id)) { [weak self] in self?.update() }
    }

    func refreshPairedDevices() {
        let next = pairedEndpoints().map(\.row)
        availability.reconcileDisconnect(with: next)
        if devices != next { devices = next }
    }

    func update() {
        refreshPairedDevices()
        updatePower()
    }

    func updatePower() {
        powered = power?()
        if powered != true { availability.forgetDisconnect() }
        powerControl.observe(powered)
        updateAvailability()
    }

    func showBuds() { openBuds?() }
    func showSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    func performDeviceShortcut(_ action: ShortcutAction, feedback: @escaping (String) -> Void) {
        guard let intent = action.connectionIntent else { return }
        guard let target = shortcutTargets[action] else {
            feedback(tr("Choose an audio device in Keyboard shortcuts.")); return
        }
        // Unlike the menu, shortcuts may run while the menu-bar power observer is stopped.
        // Only read on a deliberate press; never enable the radio or connect on launch.
        changeConnection(id: target.id, intent: intent, readPower: { self.readPowerOnce?() }, feedback: feedback)
    }

    func performMenuAction(_ action: RowAction, id: String) {
        guard panelVisible else { return }
        // Validate the exact action on click. A stale Connect must never spend
        // the one-shot Reconnect allowance, or vice versa.
        switch action {
        case .connect: guard availability.responded(id) else { return }
        case .reconnect: guard availability.canReconnect(id) else { return }
        case .disconnect: break
        }
        changeConnection(id: id, intent: action == .disconnect ? .disconnect : .connect,
                         menuAction: action, readPower: { self.power?() }, feedback: nil)
    }

    private func changeConnection(id: String, intent: DeviceConnectionIntent, menuAction: RowAction? = nil,
                                  readPower: () -> Bool?, feedback: ((String) -> Void)?) {
        guard requests.pending == nil, powerControl.target == nil else {
            feedback?(tr("Another Bluetooth change is in progress.")); return
        }
        let powerState = readPower()
        guard powerState == true else {
            availability.forgetDisconnect()
            if menuAction != nil { updatePower() }
            feedback?(powerState == nil ? tr("Bluetooth status unavailable") : tr("Bluetooth is off"))
            return
        }

        // Resolve the explicitly selected identity from the current paired list, not a
        // remembered name, visible row, or another device of the same model.
        let matches = pairedEndpoints().filter { $0.row.id == id }
        guard matches.count == 1, let endpoint = matches.first, endpoint.row.supported else {
            if menuAction != nil { update() }
            feedback?(tr("The selected audio device is no longer available.")); return
        }
        let row = endpoint.row
        // Compute toggle direction from this exact live endpoint, never cached UI,
        // the previous keypress, or a guessed state.
        let request = BluetoothMenuRequests.Request(id: row.id, connect: intent.desiredConnection(whileConnected: row.connected))
        guard row.connected != request.connect else {
            if menuAction != nil { update() }
            feedback?(request.connect ? tr("%@ is already connected.", row.name) : tr("%@ is already disconnected.", row.name))
            return
        }
        guard requests.begin(request, powered: true, supported: row.supported, connected: row.connected) else { return }
        availability.forgetDisconnect()
        availability.stop()
        // A callback from a finished attempt must not clear a newer request to the same device.
        let attempt = UUID()
        currentAttempt = attempt
        let complete: (Bool) -> Void = { [weak self] success in
            guard let self, self.currentAttempt == attempt else { return }
            self.currentAttempt = nil
            if !success && !request.connect { self.allowConnection?(request.id) }
            self.requests.finish(request, succeeded: success, name: row.name)
            self.deadline?.cancel()
            self.deadline = nil
            self.receiver?.onResult = nil
            self.receiver = nil
            self.refresh?()
            self.update()
            if success {
                feedback?(request.connect ? tr("Connected to %@.", row.name) : tr("Disconnected from %@.", row.name))
            } else {
                feedback?(request.connect ? tr("Could not connect to %@.", row.name) : tr("Could not disconnect %@.", row.name))
            }
        }
        if request.connect {
            allowConnection?(request.id)
            let recovery = recoveryRelays[request.id]
            let retryNeedsReadback = recovery != nil
            let delegate = recovery ?? ConnectionReceiver()
            delegate.onResult = { [weak self] success in
                // On a retry after a missing completion the same long-lived target
                // may receive an old callback. Trust live link state, never that
                // callback's raw status; errors are resolved by the deadline.
                guard let self, self.currentAttempt == attempt else { return }
                if retryNeedsReadback {
                    if self.linkIsConnected(request.id) { complete(true) }
                } else { complete(success) }
            }
            receiver = delegate
            guard endpoint.open(delegate) == kIOReturnSuccess else { complete(false); return }
            guard currentAttempt == attempt else { return }
            let timeout = connectionTimeout
            deadline = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled, let self, self.currentAttempt == attempt else { return }
                self.recoveryRelays[request.id] = delegate
                complete(self.linkIsConnected(request.id))
            }
        } else {
            beforeDisconnect?(request.id)
            let success = endpoint.close() == kIOReturnSuccess
            if success && menuAction == .disconnect { availability.rememberDisconnect(request.id) }
            complete(success)
        }
    }

    private func linkIsConnected(_ id: String) -> Bool {
        pairedEndpoints().contains { $0.row.id == id && $0.row.supported && $0.row.connected }
    }

    private var currentAttempt: UUID?
}

@MainActor
final class ConnectionReceiver: NSObject {
    var onResult: ((Bool) -> Void)?
    @objc nonisolated func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        onMain { self.onResult?(status == kIOReturnSuccess) }
    }
}

/// Snapshot and operations are bound to the same framework device. IOBluetooth opens
/// a Classic link; macOS owns individual audio profiles and audio output routing.
@MainActor
struct PairedAudioEndpoint {
    let row: BluetoothMenuDevice
    let open: (ConnectionReceiver) -> IOReturn
    let close: () -> IOReturn

    static func systemInventory() -> [Self] {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return paired.compactMap { device in
            guard let id = device.addressString else { return nil }
            let name = device.name ?? tr("Unknown device")
            let row = BluetoothMenuDevice(id: id, name: name, connected: device.isConnected(),
                supported: BluetoothMenuDevice.supportsActions(major: UInt32(device.deviceClassMajor),
                    minor: UInt32(device.deviceClassMinor), isKnownBuds: BudsModel.isRedmiBuds(name: name)))
            return Self(row: row,
                open: { device.openConnection($0, withPageTimeout: 0x2000, authenticationRequired: true) },
                close: { device.closeConnection() })
        }
    }
}
