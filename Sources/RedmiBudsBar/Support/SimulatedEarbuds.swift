#if DEBUG
import BudsProtocol
import Foundation

/// Speaks the earbuds' side of the protocol, so the real view model, session, and views can run
/// without hardware or Bluetooth permission. Used by tests and by `RedmiBudsBar --demo`.
@MainActor
final class SimulatedEarbuds {
    /// Raw wire values, as the firmware stores them.
    struct Hardware {
        var name = "Redmi Buds 6 Lite"
        var battery: [UInt8] = [85, 86, 90]
        var noiseMode = AmbientSoundMode.noiseCancelling
        var wearingDetection = true
        var strengths: [UInt8: UInt8] = [1: NoiseCancellingStrength.balanced.rawValue, 2: TransparencyStrength.regular.rawValue]
        var config: [ConfigCode: [UInt8]] = [
            .equalizerPreset: [EqualizerPreset.standard.rawValue],
            .equalizerCurve: curveData(.flat),
            .gestures: gestureData(longPress: .ambientSoundControl),
            .longGestures: [AmbientSoundCycle.all.rawValue, AmbientSoundCycle.noiseCancellingOff.rawValue],
            .autoAnswer: [0], .doubleConnection: [1], .adaptiveNoiseCancelling: [0], .adaptiveSound: [1],
        ]

        static func gestureData(longPress: LongGestureAction) -> [UInt8] {
            TapType.allCases.flatMap { tap in
                tap == .long ? [tap.rawValue, longPress.rawValue, longPress.rawValue] : [tap.rawValue, 1, 3]
            }
        }

        static func curveData(_ curve: EqualizerCurve) -> [UInt8] {
            [UInt8](repeating: 0, count: 7) + zip(EqualizerCurve.bandFrequencies, curve.gains).flatMap { band, gain in
                [UInt8(band >> 8), UInt8(band & 0xFF), EqualizerCurve.levelCode(for: gain)]
            }
        }
    }

    var hardware: Hardware
    var isLinked = true
    var isPaired = true
    /// While false, commands are accepted but never answered, as when the earbuds go out of range.
    var answers = true
    /// Nil keeps replies queued until `deliver()`, so tests never wait.
    private let latency: Duration?
    private let transport = RFCOMMTransport()
    private var decoder = FrameDecoder()
    private var queue: [[UInt8]] = []
    private var sequence: UInt8 = 0

    init(_ hardware: Hardware = Hardware(), latency: Duration? = nil) {
        self.hardware = hardware
        self.latency = latency
    }

    func makeModel(preferences: NoiseShortcutPreferences? = nil,
                   schedule: ConnectionCoordinator.Schedule? = nil) -> BudsViewModel {
        let environment = EarbudControlEnvironment(
            schedule: schedule ?? ConnectionCoordinator.systemSchedule, workspace: NotificationCenter(), isOnConsole: { true },
            observeConnect: { _ in {} },
            paired: { [unowned self] in
                guard isPaired else { return [] }
                return [.init(candidate: DeviceCandidate(id: "simulated", name: hardware.name, isConnected: isLinked),
                              isConnected: { [unowned self] in isLinked }, observeDisconnect: { _ in {} },
                              open: { [unowned self] _ in open() })]
            },
            releaseChannel: { [unowned self] in queue.removeAll() })
        return BudsViewModel(transport: transport, noiseShortcutPreferences: preferences, environment: environment,
                             lowBattery: LowBatteryNotifier(isEnabled: { false }, deliver: { _ in }),
                             writeFrame: { [unowned self] in receive($0) })
    }

    /// Hands every queued reply to the app, including replies to what the app sends in response.
    func deliver() {
        while !queue.isEmpty { transport.onEvent?(.data(queue.removeFirst())) }
    }

    /// An unsolicited report, for example after a long press on an earbud.
    func report(_ status: [UInt8]) {
        enqueue(Message(type: .earbudsNotify, opcode: .reportStatus, sequence: nextSequence(), payload: status))
    }

    private func open() {
        guard let latency else {
            // The channel opens on a later turn of the run loop, never inside the request to open it.
            queue.removeAll()
            onOpen = { [unowned self] in transport.onEvent?(.opened) }
            return
        }
        Task { try? await Task.sleep(for: latency * 5); transport.onEvent?(.opened) }
    }

    private var onOpen: (() -> Void)?

    /// Completes a requested connection and its handshake.
    func connect() {
        onOpen?()
        onOpen = nil
        deliver()
    }

    // MARK: Protocol

    private func nextSequence() -> UInt8 {
        defer { sequence &+= 1 }
        return sequence
    }

    private func enqueue(_ message: Message) {
        guard answers else { return }
        let frame = message.encode()
        guard let latency else { queue.append(frame); return }
        Task { try? await Task.sleep(for: latency); transport.onEvent?(.data(frame)) }
    }

    private func reply(to message: Message, _ payload: [UInt8] = []) {
        enqueue(Message(type: .response, opcode: message.opcode, sequence: message.sequence, payload: payload))
    }

    private func receive(_ frame: [UInt8]) -> Bool {
        for message in decoder.feed(frame) where message.type.isRequest { answer(message) }
        return true
    }

    private func answer(_ message: Message) {
        switch message.opcode {
        case .authChallenge:
            reply(to: message, [1] + [UInt8](repeating: 0, count: 16))
        case .authConfirm:
            enqueue(Message(type: .earbudsRequest, opcode: .authConfirm, sequence: nextSequence(), payload: [1, 0]))
        case .getDeviceInfo:
            reply(to: message, entry(0, Array(hardware.name.utf8)) + entry(1, [0x12, 0x30, 0x12, 0x30]) + entry(7, hardware.battery))
        case .getDeviceRunInfo:
            reply(to: message, entry(9, [hardware.noiseMode.rawValue]) + entry(0x0A, [hardware.wearingDetection ? 0 : 1]))
        case .getConfig:
            let codes = stride(from: 1, to: message.payload.count, by: 2).compactMap { ConfigCode(rawValue: message.payload[$0]) }
            reply(to: message, codes.flatMap(configEntries))
        case .setConfig:
            store(message.payload)
            reply(to: message)
        case .anc where message.payload.count == 3:
            if message.payload[1] == 4 { hardware.noiseMode = AmbientSoundMode(rawValue: message.payload[2]) ?? hardware.noiseMode }
            if message.payload[1] == 6 { hardware.wearingDetection = message.payload[2] == 0 }
            reply(to: message)
            enqueue(Message(type: .earbudsNotify, opcode: .reportStatus, sequence: nextSequence(),
                            payload: entry(4, [hardware.noiseMode.rawValue])))
        default:
            reply(to: message)
        }
    }

    private func entry(_ index: UInt8, _ data: [UInt8]) -> [UInt8] { [UInt8(data.count + 1), index] + data }

    private func configEntries(_ code: ConfigCode) -> [UInt8] {
        switch code {
        case .effectStrength: hardware.strengths.sorted { $0.key < $1.key }.flatMap { entry(0, [code.rawValue, $0.key, $0.value]) }
        case .earDetection: entry(0, [code.rawValue, hardware.wearingDetection ? 0 : 1])
        default: hardware.config[code].map { entry(0, [code.rawValue] + $0) } ?? []
        }
    }

    /// `len | 00 | code | data...`; 0xFF leaves the setting of that earbud unchanged.
    private func store(_ payload: [UInt8]) {
        guard payload.count > 3, let code = ConfigCode(rawValue: payload[2]) else { return }
        let data = Array(payload[3...])
        func merged(_ old: [UInt8], _ new: [UInt8]) -> [UInt8] { zip(old, new).map { $1 == 0xFF ? $0 : $1 } }
        switch code {
        case .effectStrength where data.count == 2:
            hardware.strengths[data[0]] = data[1]
        case .equalizerCurve:
            let levels = stride(from: 6, to: data.count, by: 3).compactMap { EqualizerCurve.gain(forCode: data[$0]) }
            if let curve = EqualizerCurve(gains: levels) { hardware.config[code] = Hardware.curveData(curve) }
        case .gestures:
            guard var stored = hardware.config[code], data.count == 3 else { return }
            for start in stride(from: 0, to: stored.count, by: 3) where stored[start] == data[0] {
                stored.replaceSubrange(start..<(start + 3), with: merged(Array(stored[start..<(start + 3)]), data))
            }
            hardware.config[code] = stored
        case .longGestures:
            hardware.config[code] = merged(hardware.config[code] ?? data, data)
        default:
            hardware.config[code] = data
        }
    }
}
#endif
