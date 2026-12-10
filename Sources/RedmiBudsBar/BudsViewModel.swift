import AppKit
import BudsProtocol
import Foundation
import IOBluetooth
import Observation
@preconcurrency import UserNotifications

@MainActor
@Observable
final class BudsViewModel {
    enum Connection: Equatable {
        case deviceNotFound
        case disconnected
        case connecting
        case connected
    }

    private(set) var connection: Connection = .deviceNotFound {
        didSet {
            guard connection != oldValue else { return }
            if connection == .connected { reconnectBackoff.reset() }
            reconcileRetryTimer()
        }
    }
    private(set) var state = DeviceState()
    private(set) var lastError: String?
    private(set) var deviceName = "REDMI Buds"
    /// All paired REDMI Buds devices (the Settings picker appears when there is more than one).
    private(set) var pairedDevices: [DeviceCandidate] = []
    private(set) var selectedDeviceID: String?
    /// Earbud currently playing the locating sound, if any.
    private(set) var findingTarget: FindTarget?
    private(set) var noiseModeChange = NoiseModeChange.idle
    private var shortcutChangePending = false
    var shortcutFeedback: ((String) -> Void)?
    private(set) var equalizerChangeFailed = false
    private(set) var confirmedPersonalPresetID: UUID?

    private enum EqualizerChoice: Equatable {
        case firmware(EqualizerPreset)
        case curve(EqualizerCurve, personal: SavedEqualizerPreset? = nil)

        var personalID: UUID? {
            if case .curve(_, let personal) = self { return personal?.id }
            return nil
        }

        func matches(_ state: DeviceState) -> Bool {
            switch self {
            case .firmware(let preset): state.equalizerPreset == preset
            case .curve(let curve, _): state.equalizerPreset == .custom && state.equalizerCurve == curve
            }
        }
    }

    private var pendingEqualizer: EqualizerChoice?
    private var queuedEqualizer: EqualizerChoice?
    private var equalizerReadback = DeviceState()

    static let selectedDeviceKey = "selectedDeviceAddress"

    /// Capabilities of the model resolved from the device name (the name reported by the earbuds wins).
    var budsModel: BudsModel { BudsModel.resolve(name: state.name ?? deviceName) }

    private let transport: RFCOMMTransport
    private let writeFrame: ([UInt8]) -> Bool
    private var session = BudsSession()
    private var controlModel: BudsModel.Identifier = .generic
    private var retryTimer: Timer?
    private var reconnectBackoff = ReconnectBackoff()
    private var connectSettleTask: Task<Void, Never>?
    private var reconnectWakeObserver: Any?
    private var watchForReconnect = false
    private var connectionTimeout: Task<Void, Never>?
    private var noiseModeTimeout: Task<Void, Never>?
    private var equalizerTimeout: Task<Void, Never>?
    private var connectNotification: IOBluetoothUserNotification?
    private let disconnectWatch = DisconnectWatch()
    private var observer: NotificationBridge?
    private var lowBatteryMonitor = LowBatteryMonitor(threshold: 15)

    init(transport: RFCOMMTransport = RFCOMMTransport(), monitorConnections: Bool = true,
         writeFrame: (([UInt8]) -> Bool)? = nil) {
        self.transport = transport
        self.writeFrame = writeFrame ?? transport.write
        transport.onEvent = { [weak self] event in
            onMain { self?.handle(event) }
        }
        guard monitorConnections else { return }
        observer = NotificationBridge { [weak self] in
            onMain { self?.deviceDidConnect() }

        }
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: observer, selector: #selector(NotificationBridge.deviceConnected(_:device:)))
        watchForReconnect = true
        reconnectWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.retryAfterWake() }
        }
        attemptConnection(force: false)
    }

    // MARK: Connection management

    /// Manual "Reconnect": drops the current channel (if any) and tries again regardless of ACL state.
    func reconnect() {
        Log.app.info("Manual reconnect requested")
        resetReconnectWatch()
        transport.disconnect()
        resetControlChanges()
        connection = .disconnected
        attemptConnection(force: true)
    }

    /// Switches to another paired device (Settings picker).
    func selectDevice(_ id: String) {
        guard id != selectedDeviceID else { return }
        UserDefaults.standard.set(id, forKey: Self.selectedDeviceKey)
        resetReconnectWatch()
        transport.disconnect()
        resetControlChanges()
        disconnectWatch.clear()
        state = DeviceState()
        findingTarget = nil
        connection = .disconnected
        attemptConnection(force: true)
    }

    func stopBackgroundReconnects() {
        watchForReconnect = false
        resetReconnectWatch()
        if let reconnectWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(reconnectWakeObserver)
            self.reconnectWakeObserver = nil
        }
        connectNotification?.unregister()
        connectNotification = nil
        disconnectWatch.clear()
    }

    private func resetReconnectWatch() {
        retryTimer?.invalidate()
        retryTimer = nil
        connectSettleTask?.cancel()
        connectSettleTask = nil
        reconnectBackoff.reset()
    }

    private func reconcileRetryTimer() {
        guard watchForReconnect, connection != .connected, connection != .connecting,
              connectSettleTask == nil else {
            retryTimer?.invalidate()
            retryTimer = nil
            return
        }
        guard retryTimer == nil else { return }
        let delay = TimeInterval(reconnectBackoff.nextDelay())
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] fired in
            onMain {
                guard let self, self.retryTimer === fired else { return }
                self.retryTimer = nil
                self.attemptConnection(force: false)
            }
        }
        timer.tolerance = min(5, delay * 0.1)
        retryTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func retryAfterWake() {
        guard watchForReconnect, connection != .connected, connection != .connecting else { return }
        // A connect event already waiting for the buds to expose their services takes priority.
        guard connectSettleTask == nil else { return }
        resetReconnectWatch()
        attemptConnection(force: false)
    }

    private func deviceDidConnect() {
        Log.app.info("Bluetooth device connected notification")
        guard watchForReconnect, connection != .connected, connection != .connecting,
              connectSettleTask == nil else { return }
        resetReconnectWatch()
        // Preserve the existing short service warm-up, independent of the fallback backoff.
        connectSettleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.connectSettleTask = nil
            self.attemptConnection(force: false)
        }
    }

    private func deviceDidDisconnect() {
        Log.app.info("Bluetooth device disconnected notification")
        if let device = transport.device, !device.isConnected() {
            transport.disconnect()
            connectionTimeout?.cancel()
            resetControlChanges()
            connection = .disconnected
            findingTarget = nil
        }
    }

    private func attemptConnection(force: Bool) {
        guard connection != .connected, connection != .connecting else { return }
        defer { reconcileRetryTimer() }
        let paired = RFCOMMTransport.pairedBuds()
        let candidates = paired.map(\.candidate)
        if pairedDevices != candidates { pairedDevices = candidates }
        let preferred = UserDefaults.standard.string(forKey: Self.selectedDeviceKey)
        guard let choice = DeviceSelection.choose(from: pairedDevices, preferredID: preferred),
              let device = paired.first(where: { $0.candidate.id == choice.id })?.device else {
            disconnectWatch.clear()
            connection = .deviceNotFound
            return
        }
        selectedDeviceID = choice.id
        deviceName = device.name ?? deviceName
        observeDisconnect(of: device, id: choice.id)
        guard force || device.isConnected() else {
            connection = .disconnected
            return
        }
        connection = .connecting
        state = DeviceState()
        lastError = nil
        controlModel = BudsModel.resolve(name: deviceName).id
        session = BudsSession(model: controlModel)
        connectionTimeout?.cancel()
        connectionTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self, self.connection == .connecting else { return }
            Log.transport.error("No control session response before timeout")
            self.transport.disconnect()
            self.handle(.failed(tr("Control connection timed out.")))
        }
        transport.connect(to: device, model: controlModel)
    }

    private func observeDisconnect(of device: IOBluetoothDevice, id: String) {
        disconnectWatch.select(id, register: { callback in
            let receiver = DisconnectReceiver { reported in onMain { callback(reported) } }
            guard let token = device.register(forDisconnectNotification: receiver,
                    selector: #selector(DisconnectReceiver.disconnected(_:device:))) else { return nil }
            return { withExtendedLifetime(receiver) { token.unregister() } }
        }, onDisconnect: { [weak self] in self?.deviceDidDisconnect() })
    }

    private func handle(_ event: RFCOMMTransport.Event) {
        switch event {
        case .opened:
            // The control session is ready only after the earbuds respond.
            for frame in session.begin() { send(frame) }
        case .data(let bytes):
            Log.protocolLog.debug("RX \(bytes.hexString, privacy: .public)")
            let output = session.receive(bytes)
            var rejectedEQStage = false
            for (index, frame) in output.outgoing.enumerated() {
                if !send(frame), output.equalizerCurveWriteIndices.contains(index) { rejectedEQStage = true }
            }
            if rejectedEQStage { failEqualizerChange() }
            for event in output.events { apply(event) }
        case .closed:
            connectionTimeout?.cancel()
            resetControlChanges()
            connection = .disconnected
            findingTarget = nil
        case .failed(let message):
            connectionTimeout?.cancel()
            resetControlChanges()
            lastError = message
            connection = .disconnected
        }
    }

    private func apply(_ event: BudsEvent) {
        switch event {
        case .authenticated:
            connection = .connected
            connectionTimeout?.cancel()
            Log.protocolLog.info("Authenticated")
        case .unhandled(let message):
            Log.protocolLog.notice("Unhandled frame: \(message.encode().hexString, privacy: .public)")
        case .status(let updates):
            for case .unknown(let index, let data) in updates {
                Log.protocolLog.notice("Unknown status entry \(index): \(data.hexString, privacy: .public)")
            }
        case .config(let updates):
            for case .unknown(let code, let data) in updates {
                Log.protocolLog.notice("Unknown config \(code): \(data.hexString, privacy: .public)")
            }
        case .commandAcknowledged(let opcode):
            Log.protocolLog.debug("Command acknowledged: \(opcode.code)")
        case .deviceInfo, .runInfo:
            break
        case .equalizerReadback:
            break
        }
        var confirmedEqualizerReadback = false
        let priorMode = state.noiseMode
        let priorPosition = state.position
        var updated = state
        if case .equalizerReadback = event, let pendingEqualizer {
            equalizerReadback.apply(event, model: controlModel)
            if pendingEqualizer.matches(equalizerReadback) {
                confirmedEqualizerReadback = true
                updated.equalizerPreset = equalizerReadback.equalizerPreset
                if let curve = equalizerReadback.equalizerCurve { updated.equalizerCurve = curve }
                equalizerTimeout?.cancel()
                confirmedPersonalPresetID = pendingEqualizer.personalID
                self.pendingEqualizer = nil
                Log.protocolLog.info("Equalizer selection confirmed")
            }
        } else {
            updated.apply(event, model: controlModel)
            if pendingEqualizer != nil {
                updated.equalizerPreset = state.equalizerPreset
                updated.equalizerCurve = state.equalizerCurve
            }
        }
        if pendingEqualizer == nil && (updated.equalizerPreset != .custom
            || (updated.equalizerCurve != state.equalizerCurve && !confirmedEqualizerReadback)) {
            confirmedPersonalPresetID = nil
        }
        if state != updated { state = updated }
        if case .equalizerReadback = event { sendQueuedEqualizer() }
        if let mode = updated.noiseMode, mode != priorMode {
            Log.protocolLog.info("Active noise mode \(mode.rawValue)")
        }
        if noiseModeChange.pending != nil, noiseModeChange.confirm(updated.noiseMode) {
            noiseModeTimeout?.cancel()
            if shortcutChangePending {
                shortcutChangePending = false
                if let mode = updated.noiseMode { shortcutFeedback?(mode.title) }
            }
        } else if noiseModeChange == .failed, updated.noiseMode != priorMode {
            noiseModeChange = .idle
        } else if case .commandAcknowledged(.anc) = event, noiseModeChange.pending != nil {
            run(.requestRunInfo)
        }
        if case .deviceInfo = event, connection == .connecting {
            connection = .connected
            connectionTimeout?.cancel()
            Log.protocolLog.info("Device info received; control session connected")
        }
        if case .config(let updates) = event {
            if controlModel == .buds6Lite, noiseModeChange.pending == nil,
               let notified = updates.reversed().lazy.compactMap({ update -> AmbientSoundMode? in
                   if case .noiseModeChanged(let mode, _) = update { return mode }
                   return nil
               }).first, noiseModeChange.begin(notified, current: updated.noiseMode) {
                verifyNoiseMode()
                run(.requestRunInfo)
            }
            for case .earbudsPosition(let flags) in updates {
                if controlModel == .buds6Lite, flags != priorPosition {
                    run(.requestDeviceInfo)
                }
                Log.protocolLog.info("Earbuds position flags: \(flags.rawValue, format: .hex)")
            }
        }
        switch event {
        case .status, .deviceInfo: checkLowBattery()
        default: break
        }
    }

    // MARK: Low battery notification

    static let lowBatteryDefaultsKey = "lowBatteryNotifications"

    private var lowBatteryNotificationsEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.lowBatteryDefaultsKey) as? Bool ?? true
    }

    private func checkLowBattery() {
        let low = lowBatteryMonitor.update(state.battery)
        guard lowBatteryNotificationsEnabled, !low.isEmpty else { return }
        for position in low {
            let level = (position == .left ? state.battery.left : state.battery.right)?.percent ?? 0
            let side = position == .left ? tr("Left") : tr("Right")
            notify(title: tr("Low battery"), body: tr("%@ earbud is at %d%%.", side, level))
        }
    }

    private func notify(title: String, body: String) {
        // UNUserNotificationCenter requires a bundled app.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    @discardableResult
    private func send(_ frame: [UInt8]) -> Bool {
        Log.protocolLog.debug("TX \(frame.hexString, privacy: .public)")
        guard writeFrame(frame) else {
            Log.protocolLog.error("Dropped frame (channel not writable)")
            lastError = tr("Could not send a command to the earbuds.")
            return false
        }
        return true
    }

    @discardableResult
    private func run(_ command: Command) -> Bool {
        guard connection == .connected else { return false }
        var accepted = true
        for frame in session.send(command) { if !send(frame) { accepted = false } }
        return accepted
    }

    // A local write is not a device confirmation. Read just the changed setting once.
    private func change(_ command: Command, reading key: ConfigCode) {
        if run(command) { run(.requestConfig([key])) }
    }

    // MARK: User actions (device-reported state remains authoritative)

    func setNoiseMode(_ mode: AmbientSoundMode) {
        guard connection == .connected,
              noiseModeChange.begin(mode, current: state.noiseMode) else { return }
        guard run(.setNoiseMode(mode)) else {
            noiseModeChange.expire()
            if shortcutChangePending {
                shortcutChangePending = false
                shortcutFeedback?(lastError ?? tr("Noise mode change not confirmed"))
            }
            return
        }
        verifyNoiseMode()
    }

    func toggleNoiseModeFromShortcut() {
        guard connection == .connected else { shortcutFeedback?(tr("Earbuds disconnected")); return }
        guard noiseModeChange.pending == nil else { return }
        guard let target = NoiseModeChange.shortcutTarget(current: state.noiseMode,
                                                          supported: budsModel.ambientSoundModes) else {
            shortcutFeedback?(tr("Noise mode shortcut unavailable"))
            return
        }
        shortcutChangePending = true
        setNoiseMode(target)
    }

    private func verifyNoiseMode() {
        noiseModeTimeout?.cancel()
        let reads = controlModel == .buds6Lite ? 11 : 0
        noiseModeTimeout = Task { [weak self] in
            for _ in 0..<reads {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.noiseModeChange.pending != nil else { return }
                self.run(.requestRunInfo)
            }
            try? await Task.sleep(for: reads == 0 ? .seconds(3) : .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.noiseModeChange.expire()
            if self.shortcutChangePending {
                self.shortcutChangePending = false
                self.shortcutFeedback?(tr("Noise mode change not confirmed"))
            }
        }
    }

    private func resetControlChanges() {
        noiseModeTimeout?.cancel()
        noiseModeChange = .idle
        if shortcutChangePending {
            shortcutChangePending = false
            shortcutFeedback?(tr("Earbuds disconnected"))
        }
        equalizerTimeout?.cancel()
        pendingEqualizer = nil
        queuedEqualizer = nil
        confirmedPersonalPresetID = nil
        equalizerChangeFailed = false
    }

    func setNoiseCancellingStrength(_ value: NoiseCancellingStrength) {
        change(.setNoiseCancellingStrength(value), reading: .effectStrength)
    }

    func setTransparencyStrength(_ value: TransparencyStrength) {
        change(.setTransparencyStrength(value), reading: .effectStrength)
    }

    func setEqualizerPreset(_ value: EqualizerPreset) {
        requestEqualizerChange(.firmware(value))
    }

    func setAdaptiveNoiseCancelling(_ on: Bool) {
        change(.setBoolean(.adaptiveNoiseCancelling, on), reading: .adaptiveNoiseCancelling)
    }

    func setAdaptiveSound(_ on: Bool) {
        change(.setBoolean(.adaptiveSound, on), reading: .adaptiveSound)
    }

    func setAutoAnswer(_ on: Bool) {
        change(.setBoolean(.autoAnswer, on), reading: .autoAnswer)
    }

    func setDoubleConnection(_ on: Bool) {
        change(.setBoolean(.doubleConnection, on), reading: .doubleConnection)
    }

    func setWearingDetection(_ on: Bool) {
        change(.setWearingDetection(on), reading: .earDetection)
    }

    func setGesture(tap: TapType, position: EarbudPosition, action: UInt8) {
        change(.setGesture(tap: tap, position: position, action: action), reading: .gestures)
    }

    func setAmbientSoundCycle(position: EarbudPosition, cycle: AmbientSoundCycle) {
        change(.setAmbientSoundCycle(position: position, cycle: cycle), reading: .longGestures)
    }

    func applyCustomPreset(_ preset: CustomEqualizerPreset) {
        applyCustomCurve(preset.curve)
    }

    func applyCustomCurve(_ curve: EqualizerCurve) {
        guard budsModel.supportsCustomEqualizer else { return }
        requestEqualizerChange(.curve(curve))
    }

    func applySavedPreset(_ preset: SavedEqualizerPreset) {
        guard budsModel.supportsCustomEqualizer else { return }
        requestEqualizerChange(.curve(preset.curve, personal: preset))
    }

    private func requestEqualizerChange(_ choice: EqualizerChoice) {
        guard connection == .connected else { return }
        if let pendingEqualizer {
            // Finish the write/readback already on the wire, then apply the most recent click.
            queuedEqualizer = choice == pendingEqualizer ? nil : choice
            return
        }
        guard equalizerChangeFailed || !choice.matches(state) else {
            confirmedPersonalPresetID = choice.personalID
            return
        }
        pendingEqualizer = choice
        equalizerReadback = DeviceState()
        equalizerChangeFailed = false
        equalizerTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.failEqualizerChange()
        }
        let command: Command
        switch choice {
        case .firmware(let preset): command = .setEqualizerPreset(preset)
        case .curve(let curve, _): command = .setCustomEqualizer(curve)
        }
        if !run(command) { failEqualizerChange() }
    }

    private func failEqualizerChange() {
        equalizerTimeout?.cancel()
        session.cancelEqualizerChange()
        pendingEqualizer = nil
        equalizerChangeFailed = true
        sendQueuedEqualizer()
    }

    private func sendQueuedEqualizer() {
        guard pendingEqualizer == nil, let next = queuedEqualizer else { return }
        queuedEqualizer = nil
        requestEqualizerChange(next)
    }

    /// The queued choice takes precedence in the UI; the active preset still comes from device readback.
    var equalizerApplyingTitle: String? {
        switch queuedEqualizer ?? pendingEqualizer {
        case .firmware(let preset): preset.title
        case .curve(let curve, let personal): personal?.name ?? CustomEqualizerPreset.matching(curve)?.title ?? tr("Custom EQ")
        case nil: nil
        }
    }

    func toggleFind(_ target: FindTarget) {
        guard connection == .connected else { return }
        if findingTarget == target {
            if run(.stopFindEarbuds) { findingTarget = nil }
        } else {
            // The first frame stops the previous target; track each accepted command individually.
            let frames = session.send(.startFindEarbuds(target))
            for (index, frame) in frames.enumerated() {
                guard send(frame) else { return }
                findingTarget = index == 0 ? nil : target
            }
        }
    }

    /// Refresh controls that can be displayed for the current device.
    func refresh() {
        run(.requestDeviceInfo)
        run(.requestRunInfo)
        let config: [ConfigCode] = budsModel.id == .buds6Lite
            ? [.gestures, .longGestures, .autoAnswer, .equalizerPreset, .equalizerCurve]
            : ConfigCode.initialRequests
        run(.requestConfig(config))
    }
}

/// Objective-C target for IOBluetooth user notifications (selector based API).
final class NotificationBridge: NSObject {
    private let onConnect: () -> Void

    init(onConnect: @escaping () -> Void) {
        self.onConnect = onConnect
    }

    @objc func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if BudsModel.isRedmiBuds(name: device.name) { onConnect() }
    }

}

private final class DisconnectReceiver: NSObject {
    let callback: (String) -> Void
    init(_ callback: @escaping (String) -> Void) { self.callback = callback }
    @objc func disconnected(_ token: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let id = device.addressString ?? device.name { callback(id) }
    }
}

/// Runs `work` on the main actor. IOBluetooth may deliver notifications and channel callbacks on
/// a background thread, so callbacks hop to the main queue (FIFO, preserving event order) when needed.
func onMain(_ work: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated(work)
    } else {
        DispatchQueue.main.async { MainActor.assumeIsolated(work) }
    }
}
