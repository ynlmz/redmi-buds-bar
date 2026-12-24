import AppKit
import BudsProtocol
import IOBluetooth
import Observation

enum BluetoothMenuDeviceKind: CaseIterable {
    case earbuds, headphones, speaker, audio, phone, computer, keyboard, mouse, keyboardAndMouse, gameController, unknown

    static func identify(major: UInt32, minor: UInt32, isKnownBuds: Bool) -> Self {
        switch major {
        case 1: return .computer
        case 2: return .phone
        case 4:
            if isKnownBuds && [0, 1, 2, 6].contains(minor) { return .earbuds }
            switch minor {
            case 1, 2, 6: return .headphones
            case 5: return .speaker
            default: return .audio
            }
        case 5:
            switch minor & 0x30 {
            case 0x10: return .keyboard
            case 0x20: return .mouse
            case 0x30: return .keyboardAndMouse
            default: return [1, 2].contains(minor & 0x0F) ? .gameController : .unknown
            }
        case 0, 31: return isKnownBuds ? .earbuds : .unknown
        default: return .unknown
        }
    }

    var symbol: String {
        switch self {
        case .earbuds, .headphones: "headphones"
        case .speaker: "hifispeaker"
        case .audio: "waveform"
        case .phone: "iphone"
        case .computer: "laptopcomputer"
        case .keyboard: "keyboard"
        case .mouse: "computermouse"
        case .keyboardAndMouse: "keyboard"
        case .gameController: "gamecontroller"
        case .unknown: "antenna.radiowaves.left.and.right"
        }
    }

    var title: String {
        switch self {
        case .earbuds: tr("Bluetooth earbuds")
        case .headphones: tr("Bluetooth headphones")
        case .speaker: tr("Bluetooth speaker")
        case .audio: tr("Bluetooth audio device")
        case .phone: tr("Bluetooth phone")
        case .computer: tr("Bluetooth computer")
        case .keyboard: tr("Bluetooth keyboard")
        case .mouse: tr("Bluetooth mouse")
        case .keyboardAndMouse: tr("Bluetooth keyboard and mouse")
        case .gameController: tr("Bluetooth game controller")
        case .unknown: tr("Bluetooth device")
        }
    }
}

struct BluetoothMenuDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let connected: Bool
    let supported: Bool
    var kind: BluetoothMenuDeviceKind = .unknown

    static func menuOrder(_ entries: [Self]) -> [Self] {
        let grouped = groups(entries)
        return grouped.connected + grouped.paired
    }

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

enum DeviceShortcutFeedback: Equatable {
    case message(String)
    case connecting
    case finishedConnecting(String)
}

/// Main-actor menu controller. The framework's async callback confirms link creation;
/// its result does not promise an audio profile or select the Mac's output device.
@MainActor
@Observable
final class BluetoothDeviceMenu {
    let shortcutTargets: DeviceShortcutTargets
    let requests = BluetoothMenuRequests()
    private var panelVisible = false
    private let connectionTimeout: Duration
    private let now: () -> ContinuousClock.Instant
    // Success confirms the Classic link before the user necessarily hears audio.
    // No timer: consult this deadline only on a deliberate Toggle shortcut.
    private var toggleGrace: (id: String, until: ContinuousClock.Instant)?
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
         now: @escaping () -> ContinuousClock.Instant = { .now },
         pairedEndpoints: @escaping @MainActor () -> [PairedAudioEndpoint] = { PairedAudioEndpoint.systemInventory() }) {
        self.shortcutTargets = DeviceShortcutTargets(defaults: defaults)
        self.pairedEndpoints = pairedEndpoints
        self.connectionTimeout = connectionTimeout
        self.now = now
        self.powerOptIn = powerOptIn
        self.hasPowerHelper = hasPowerHelper
        self.runPower = runPower
    }

    private func requestPower(_ on: Bool, current: Bool?, completion: ((BluetoothPowerControl.Failure?) -> Void)? = nil) {
        powerControl.request(on, current: current,
            permitted: powerShortcutsAvailable && requests.pending == nil,
            run: runPower, readOnce: { [weak self] in self?.readPowerOnce?() }, completion: completion)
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
    }

    func canToggleMenuDevice(id: String) -> Bool {
        guard panelVisible, powered == true, requests.pending == nil, powerControl.target == nil else { return false }
        let matches = devices.filter { $0.id == id }
        return matches.count == 1 && matches.first?.supported == true
    }

    func toggleMenuDevice(id: String) {
        guard canToggleMenuDevice(id: id) else { return }
        changeConnection(id: id, intent: .toggle, feedback: nil)
    }

    func refreshPairedDevices() {
        let next = pairedEndpoints().map(\.row)
        if let grace = toggleGrace, !next.contains(where: { $0.id == grace.id && $0.connected }) {
            toggleGrace = nil
        }
        if devices != next { devices = next }
    }

    func update() {
        refreshPairedDevices()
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

    func performDeviceShortcut(_ action: ShortcutAction, feedback: @escaping (DeviceShortcutFeedback) -> Void) {
        guard let intent = action.connectionIntent else { return }
        guard let target = shortcutTargets[action] else {
            feedback(.message(tr("Choose an audio device in Keyboard shortcuts."))); return
        }
        changeConnection(id: target.id, intent: intent, feedback: feedback)
    }

    private func currentEndpoint(id: String) -> PairedAudioEndpoint? {
        let matches = pairedEndpoints().filter { $0.row.id == id }
        guard matches.count == 1, let endpoint = matches.first, endpoint.row.supported else { return nil }
        return endpoint
    }

    private func changeConnection(id: String, intent: DeviceConnectionIntent, feedback: ((DeviceShortcutFeedback) -> Void)?) {
        let isToggleShortcut = intent == .toggle && feedback != nil
        if isToggleShortcut, requests.pending == .init(id: id, connect: true) { return }
        guard requests.pending == nil, powerControl.target == nil else {
            feedback?(.message(tr("Another Bluetooth change is in progress."))); return
        }
        // A row press and a keyboard shortcut share a single fresh power
        // read. Never turn the radio on or rely on a previously drawn row.
        let on = readPowerOnce?()
        guard on == true else {
            if panelVisible { powered = on }
            feedback?(.message(on == nil ? tr("Bluetooth status unavailable") : tr("Bluetooth is off")))
            return
        }

        // Resolve the explicitly selected identity from the current paired list, not a
        // remembered name, visible row, or another device of the same model.
        guard let endpoint = currentEndpoint(id: id) else {
            if panelVisible { refreshPairedDevices() }
            feedback?(.message(tr("The selected audio device is no longer available."))); return
        }
        let row = endpoint.row
        if let grace = toggleGrace, grace.id == row.id {
            if isToggleShortcut && row.connected && now() < grace.until { return }
            if !row.connected || isToggleShortcut { toggleGrace = nil }
        }
        // Compute toggle direction from this exact live endpoint, never cached UI,
        // the previous keypress, or a guessed state.
        let request = BluetoothMenuRequests.Request(id: row.id, connect: intent.desiredConnection(whileConnected: row.connected))
        guard row.connected != request.connect else {
            feedback?(.message(request.connect ? tr("%@ is already connected.", row.name) : tr("%@ is already disconnected.", row.name)))
            return
        }
        guard requests.begin(request, powered: true, supported: row.supported, connected: row.connected) else { return }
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
            if success && !request.connect && self.toggleGrace?.id == request.id { self.toggleGrace = nil }
            let message: String
            if success {
                message = request.connect ? tr("Connected to %@.", row.name) : tr("Disconnected from %@.", row.name)
            } else {
                message = request.connect ? tr("Could not connect to %@.", row.name) : tr("Could not disconnect %@.", row.name)
            }
            if isToggleShortcut && request.connect {
                if success { self.toggleGrace = (request.id, self.now().advanced(by: .seconds(1))) }
                feedback?(.finishedConnecting(message))
            } else {
                feedback?(.message(message))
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
            // Synchronous completion or refusal must never leave a spinner behind.
            if isToggleShortcut { feedback?(.connecting) }
            let timeout = connectionTimeout
            deadline = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled, let self, self.currentAttempt == attempt else { return }
                self.recoveryRelays[request.id] = delegate
                complete(self.linkIsConnected(request.id))
            }
        } else {
            beforeDisconnect?(request.id)
            complete(endpoint.close() == kIOReturnSuccess)
        }
    }

    private func linkIsConnected(_ id: String) -> Bool {
        currentEndpoint(id: id)?.row.connected == true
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
            let major = UInt32(device.deviceClassMajor), minor = UInt32(device.deviceClassMinor)
            let isKnownBuds = BudsModel.isRedmiBuds(name: name)
            let row = BluetoothMenuDevice(id: id, name: name, connected: device.isConnected(),
                supported: BluetoothMenuDevice.supportsActions(major: major, minor: minor, isKnownBuds: isKnownBuds),
                kind: BluetoothMenuDeviceKind.identify(major: major, minor: minor, isKnownBuds: isKnownBuds))
            return Self(row: row,
                open: { device.openConnection($0, withPageTimeout: 0x2000, authenticationRequired: true) },
                close: { device.closeConnection() })
        }
    }
}
