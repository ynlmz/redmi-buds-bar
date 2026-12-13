import AppKit
import BudsProtocol
import Foundation
import Observation
@preconcurrency import UserNotifications

@MainActor
@Observable
final class BudsViewModel {
    enum Connection: Equatable {
        case deviceNotFound
        case disconnected
        case connecting
        case controlsUnavailable
        case connected
    }

    private(set) var connection: Connection = .deviceNotFound {
        didSet {
            guard connection != oldValue else { return }
            coordinator.stateChanged(connection)
        }
    }
    private(set) var state = DeviceState()
    private(set) var lastError: String?
    private(set) var commandError: String?
    private(set) var deviceName = "REDMI Buds"
    /// All paired REDMI Buds devices (the Settings picker appears when there is more than one).
    private(set) var pairedDevices: [DeviceCandidate] = []
    private(set) var selectedDeviceID: String?
    /// Earbud currently playing the locating sound, if any.
    private(set) var findingTarget: FindTarget?
    private(set) var noiseModeChange = NoiseModeChange.idle
    let noiseShortcutPreferences: NoiseShortcutPreferences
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

    var noiseShortcutSupportedModes: [AmbientSoundMode]? {
        if connection == .connected { return budsModel.ambientSoundModes }
        // A known paired model remains configurable offline. Do not assume a
        // generic placeholder is an actual device when not connected.
        guard let candidate = pairedDevices.first(where: { $0.id == selectedDeviceID }) else { return nil }
        let model = BudsModel.resolve(name: candidate.name)
        return model.id == .generic ? nil : model.ambientSoundModes
    }

    private let transport: RFCOMMTransport
    private let writeFrame: ([UInt8]) -> Bool
    private var session = BudsSession()
    private var controlModel: BudsModel.Identifier = .generic
    private var reconnectSuppressed: Set<String> = []
    private let coordinator: ConnectionCoordinator
    private let environment: EarbudControlEnvironment
    private var workspaceTokens: [NSObjectProtocol] = []
    private var cancelConnect: (() -> Void)?
    private var activeEpoch: UUID?
    private var controlAttempt: UUID?
    private var linkIsConnected: (() -> Bool)?
    private(set) var sessionActive = false
    private var noiseModeTimeout: Task<Void, Never>?
    private var equalizerTimeout: Task<Void, Never>?
    private let disconnectWatch = DisconnectWatch()
    private var lowBatteryMonitor = LowBatteryMonitor(threshold: 15)

    init(transport: RFCOMMTransport = RFCOMMTransport(), monitorConnections: Bool = true,
         noiseShortcutPreferences: NoiseShortcutPreferences? = nil,
         environment: EarbudControlEnvironment? = nil,
         writeFrame: (([UInt8]) -> Bool)? = nil) {
        self.noiseShortcutPreferences = noiseShortcutPreferences ?? NoiseShortcutPreferences()
        let connections = environment ?? .system(transport)
        self.coordinator = ConnectionCoordinator(schedule: connections.schedule)
        self.transport = transport
        self.environment = connections
        self.writeFrame = writeFrame ?? transport.write
        coordinator.attempt = { [weak self] in self?.attemptConnection(force: false) }
        guard monitorConnections else {
            sessionActive = true
            listenForControlEvents()
            return
        }

        // Observe the login session, not application focus. A menu extra rarely becomes key.
        let names = [NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification]
        workspaceTokens = names.map { name in
            self.environment.workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                onMain { self?.workspaceChanged(name) }
            }
        }
        if self.environment.isOnConsole() { acquireControl() }
    }

    private func workspaceChanged(_ name: Notification.Name) {
        guard !workspaceTokens.isEmpty else { return }
        if name == NSWorkspace.sessionDidResignActiveNotification || !environment.isOnConsole() {
            releaseControl()
        } else if !sessionActive {
            acquireControl()
        } else if name == NSWorkspace.didWakeNotification {
            // A disconnect may have been missed during sleep. Recheck once,
            // not on a timer, and never start a second live handshake.
            if linkIsConnected?() == false { deviceDidDisconnect() }
            coordinator.woke()
        }
    }

    private func acquireControl() {
        guard !sessionActive else { return }
        sessionActive = true
        Log.app.info("Console session active; checking earbud controls")
        let epoch = UUID()
        activeEpoch = epoch
        cancelConnect = environment.observeConnect { [weak self] in
            guard let self, self.activeEpoch == epoch else { return }
            self.coordinator.connectedNotice()
        }
        coordinator.start()
        attemptConnection(force: false)
    }

    private func listenForControlEvents() {
        let token = UUID()
        controlAttempt = token
        transport.onEvent = { [weak self] event in
            onMain {
                guard let self, self.sessionActive, self.controlAttempt == token else { return }
                self.handle(event)
            }
        }
    }

    private func closeControlChannel() {
        // An externally driven, unmonitored transport has one event stream
        // across reconnections. Monitored attempts each have their own token.
        if activeEpoch != nil || !sessionActive {
            controlAttempt = nil
            transport.onEvent = nil
        }
        coordinator.endHandshake()
        environment.releaseChannel()
    }

    private func releaseControl() {
        guard sessionActive else { return }
        sessionActive = false
        Log.app.info("Releasing earbud control channel for session change or termination")
        activeEpoch = nil
        coordinator.stop()
        cancelConnect?()
        cancelConnect = nil
        disconnectWatch.clear()
        closeControlChannel()
        shortcutChangePending = false
        resetControlChanges()
        state = DeviceState()
        session = BudsSession()
        findingTarget = nil
        lastError = nil
        linkIsConnected = nil
        connection = .disconnected
    }

    // MARK: Connection management

    /// A control-only retry must not establish a new Bluetooth link if it just dropped.
    func reconnect() {
        guard sessionActive else { return }
        let controlsOnly = connection == .controlsUnavailable
        Log.app.info("Manual reconnect requested")
        if let selectedDeviceID { resumeAutomaticReconnect(id: selectedDeviceID) }
        coordinator.reset()
        closeControlChannel()
        resetControlChanges()
        connection = .disconnected
        attemptConnection(force: !controlsOnly)
    }

    /// Switches to another paired device (Settings picker).
    func selectDevice(_ id: String) {
        guard sessionActive, id != selectedDeviceID else { return }
        resumeAutomaticReconnect(id: id)
        UserDefaults.standard.set(id, forKey: Self.selectedDeviceKey)
        coordinator.reset()
        closeControlChannel()
        resetControlChanges()
        disconnectWatch.clear()
        state = DeviceState()
        findingTarget = nil
        connection = .disconnected
        attemptConnection(force: true)
    }

    func pauseAutomaticReconnect(id: String) {
        reconnectSuppressed.insert(id)
        guard id == selectedDeviceID else { return }
        // Cancel service discovery before closing the classic link. SDP can itself open a link.
        closeControlChannel()
        resetControlChanges()
        connection = .disconnected
        findingTarget = nil
    }

    func resumeAutomaticReconnect(id: String) {
        reconnectSuppressed.remove(id)
    }

    func stopBackgroundReconnects() {
        workspaceTokens.forEach { environment.workspace.removeObserver($0) }
        workspaceTokens.removeAll()
        releaseControl()
    }

    private func deviceDidDisconnect() {
        guard sessionActive, linkIsConnected?() == false else { return }
        Log.app.info("Bluetooth link disconnected")
        lastError = nil
        closeControlChannel()
        resetControlChanges()
        connection = .disconnected
        findingTarget = nil
    }

    private func attemptConnection(force: Bool) {
        guard sessionActive, connection != .connected, connection != .connecting else { return }
        defer { coordinator.reconcile() }
        let paired = environment.paired()
        let candidates = paired.map(\.candidate)
        if pairedDevices != candidates { pairedDevices = candidates }
        let preferred = UserDefaults.standard.string(forKey: Self.selectedDeviceKey)
        guard let choice = DeviceSelection.choose(from: pairedDevices, preferredID: preferred),
              let endpoint = paired.first(where: { $0.candidate.id == choice.id }) else {
            linkIsConnected = nil
            disconnectWatch.clear()
            connection = .deviceNotFound
            return
        }
        selectedDeviceID = choice.id
        deviceName = choice.name
        linkIsConnected = endpoint.isConnected
        disconnectWatch.select(choice.id, register: endpoint.observeDisconnect,
                               onDisconnect: { [weak self] in self?.deviceDidDisconnect() })
        guard !reconnectSuppressed.contains(choice.id), force || endpoint.isConnected() else {
            connection = .disconnected
            return
        }
        connection = .connecting
        state = DeviceState()
        lastError = nil
        controlModel = BudsModel.resolve(name: deviceName).id
        session = BudsSession(model: controlModel)
        listenForControlEvents()
        coordinator.beginHandshake { [weak self] in
            guard let self, self.connection == .connecting else { return }
            Log.transport.error("No control session response before timeout")
            self.handle(.failed(tr("Control connection timed out.")))
        }
        endpoint.open(controlModel)
    }

    private func controlEnded(error: String?) {
        let linkedWithoutControls = linkIsConnected?() == true
        closeControlChannel()
        resetControlChanges()
        findingTarget = nil
        lastError = error
        connection = linkedWithoutControls ? .controlsUnavailable : .disconnected
        if linkedWithoutControls { coordinator.retryBusyChannelOnce() }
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
            controlEnded(error: nil)
        case .failed(let message):
            controlEnded(error: message)
        }
    }

    private func apply(_ event: BudsEvent) {
        switch event {
        case .authenticated:
            connection = .connected
            coordinator.endHandshake()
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
            coordinator.endHandshake()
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
            commandError = tr("Could not send a command to the earbuds.")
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
        if run(command) { commandError = nil; run(.requestConfig([key])) }
    }

    // MARK: User actions (device-reported state remains authoritative)

    func setNoiseMode(_ mode: AmbientSoundMode) {
        guard connection == .connected,
              noiseModeChange.begin(mode, current: state.noiseMode) else { return }
        guard run(.setNoiseMode(mode)) else {
            noiseModeChange.expire()
            if shortcutChangePending {
                shortcutChangePending = false
                shortcutFeedback?(commandError ?? tr("Noise mode change not confirmed"))
            }
            return
        }
        commandError = nil
        verifyNoiseMode()
    }

    func toggleNoiseModeFromShortcut() {
        guard connection == .connected else { shortcutFeedback?(tr("Earbuds disconnected")); return }
        guard noiseModeChange.pending == nil else { return }
        let modes = budsModel.ambientSoundModes
        let cycle = noiseShortcutPreferences.cycle
        guard cycle.activeModes(supported: modes).count >= 2 else {
            shortcutFeedback?(tr("The selected modes aren't available on these earbuds."))
            return
        }
        guard let target = cycle.nextMode(after: state.noiseMode, supported: modes) else {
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
        commandError = nil
        noiseModeTimeout?.cancel()
        noiseModeChange = .idle
        if state.noiseMode != nil { state.noiseMode = nil }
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
        if run(command) { commandError = nil } else { failEqualizerChange() }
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
            if run(.stopFindEarbuds) { findingTarget = nil; commandError = nil }
        } else {
            // The first frame stops the previous target; track each accepted command individually.
            let frames = session.send(.startFindEarbuds(target))
            for (index, frame) in frames.enumerated() {
                guard send(frame) else { return }
                findingTarget = index == 0 ? nil : target
            }
            commandError = nil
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

/// Runs `work` on the main actor. IOBluetooth may deliver notifications and channel callbacks on
/// a background thread, so callbacks hop to the main queue (FIFO, preserving event order) when needed.
func onMain(_ work: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated(work)
    } else {
        DispatchQueue.main.async { MainActor.assumeIsolated(work) }
    }
}
