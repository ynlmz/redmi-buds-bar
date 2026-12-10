public enum BudsEvent: Equatable, Sendable {
    /// The earbuds confirmed authentication; initial info requests were queued for sending.
    case authenticated
    case deviceInfo(DeviceInfo)
    case runInfo(RunInfo)
    case status([StatusUpdate])
    case config([ConfigUpdate])
    /// A configuration reply correlated to the last successful equalizer write.
    case equalizerReadback([ConfigUpdate])
    /// A response to a command we sent (ANC / SET_CONFIG).
    case commandAcknowledged(Opcode)
    /// A frame this implementation does not interpret; log it.
    case unhandled(Message)
}

public struct SessionOutput: Equatable, Sendable {
    public var outgoing: [[UInt8]] = []
    public var events: [BudsEvent] = []
    /// Failed writes at these offsets cannot produce an EQ acknowledgement. Other traffic in the
    /// same batch, including unrelated notification ACKs, must not cancel pending EQ changes.
    public fileprivate(set) var equalizerCurveWriteIndices: Set<Int> = []

    public init(outgoing: [[UInt8]] = [], events: [BudsEvent] = []) {
        self.outgoing = outgoing
        self.events = events
    }
}

/// Pure protocol state machine: feed it received bytes, send what it returns.
/// Most models use the Gadgetbridge handshake; the Buds 6 Lite FD2D endpoint accepts direct requests.
public struct BudsSession: Sendable {
    private var decoder = FrameDecoder()
    private var builder = CommandBuilder()
    private var isLite = false
    private enum EqualizerStage: Sendable {
        case preset
        case customSlot(EqualizerCurve)
        case curve
    }

    private var equalizerWrite: (sequence: UInt8, stage: EqualizerStage)?
    private var equalizerReads: Set<UInt8> = []
    private let makeChallenge: @Sendable () -> [UInt8]

    public init(challenge: @escaping @Sendable () -> [UInt8] = { Authentication.randomChallenge() }) {
        self.makeChallenge = challenge
    }

    public init(model: BudsModel.Identifier) {
        self.init()
        isLite = model == .buds6Lite
    }

    /// Frames to send right after the RFCOMM channel opened.
    public mutating func begin() -> [[UInt8]] {
        decoder = FrameDecoder()
        builder = CommandBuilder(requestType: isLite ? .earbudsRequest : .phoneRequest)
        cancelEqualizerChange()
        if isLite {
            return builder.frames(.requestDeviceInfo)
                + builder.frames(.requestRunInfo)
                + builder.frames(.requestConfig([.equalizerPreset, .equalizerCurve]))
        }
        let challenge = makeChallenge()
        let message = builder.message(.authChallenge, payload: [0x01] + challenge)
        return [message.encode()]
    }

    public mutating func send(_ command: Command) -> [[UInt8]] {
        switch command {
        case .setEqualizerPreset:
            cancelEqualizerChange()
            equalizerWrite = (builder.sequence, .preset)
        case .setCustomEqualizer(let curve):
            cancelEqualizerChange()
            equalizerWrite = (builder.sequence, .customSlot(curve))
            return builder.frames(.setEqualizerPreset(.custom))
        default: break
        }
        return builder.frames(command)
    }

    public mutating func cancelEqualizerChange() {
        equalizerWrite = nil
        equalizerReads.removeAll()
    }

    public mutating func receive(_ bytes: [UInt8]) -> SessionOutput {
        var output = SessionOutput()
        for message in decoder.feed(bytes) {
            handle(message, into: &output)
        }
        return output
    }

    private func acknowledge(_ message: Message) -> [UInt8] {
        Message(type: isLite ? .unknown(0x00) : .response,
                opcode: message.opcode, sequence: message.sequence).encode()
    }

    private mutating func handle(_ message: Message, into output: inout SessionOutput) {
        guard message.status == 0 else {
            if message.opcode == .setConfig, equalizerWrite?.sequence == message.sequence {
                equalizerWrite = nil
            }
            output.events.append(.unhandled(message))
            return
        }
        switch message.opcode {
        case .authChallenge:
            if !message.type.isRequest {
                // The earbuds' answer is not verified (same as Gadgetbridge).
                output.outgoing.append(builder.message(.authConfirm, payload: [0x01, 0x00]).encode())
            } else if message.payload.count >= 17 {
                let answer = Authentication.computeResponse(to: Array(message.payload[1..<17]))
                output.outgoing.append(
                    Message(type: .response, opcode: .authChallenge, sequence: message.sequence,
                            payload: [0x01] + answer).encode()
                )
            } else {
                output.events.append(.unhandled(message))
            }
        case .authConfirm:
            if message.type.isRequest {
                output.outgoing.append(
                    Message(type: .response, opcode: .authConfirm, sequence: message.sequence, payload: [0x01]).encode()
                )
                output.outgoing += builder.frames(.requestDeviceInfo)
                output.outgoing += builder.frames(.requestRunInfo)
                output.outgoing += builder.frames(.requestConfig(ConfigCode.initialRequests))
                output.events.append(.authenticated)
            }
        case .getDeviceInfo:
            output.events.append(.deviceInfo(DeviceInfo.parse(message.payload)))
        case .getDeviceRunInfo:
            output.events.append(.runInfo(RunInfo.parse(message.payload)))
        case .reportStatus:
            output.events.append(.status(StatusUpdate.parse(message.payload)))
            if message.type.isRequest { output.outgoing.append(acknowledge(message)) }
        case .getConfig:
            let updates = ConfigUpdate.parse(message.payload, isNotification: false)
            if equalizerReads.remove(message.sequence) != nil {
                output.events.append(.equalizerReadback(updates))
            } else {
                output.events.append(.config(updates))
            }
        case .notifyConfig:
            output.events.append(.config(ConfigUpdate.parse(message.payload, isNotification: true)))
            if message.type.isRequest { output.outgoing.append(acknowledge(message)) }
        case .anc, .setConfig:
            if !message.type.isRequest {
                if message.opcode == .setConfig, let write = equalizerWrite,
                   write.sequence == message.sequence {
                    if case .customSlot(let curve) = write.stage {
                        // Do not write a curve while the device is still switching into its custom slot.
                        equalizerWrite = (builder.sequence, .curve)
                        output.equalizerCurveWriteIndices.insert(output.outgoing.count)
                        output.outgoing += builder.frames(.setCustomEqualizer(curve))
                    } else {
                        equalizerWrite = nil
                        let keys: [ConfigCode]
                        if case .curve = write.stage {
                            keys = [.equalizerPreset, .equalizerCurve]
                        } else {
                            keys = [.equalizerPreset]
                        }
                        let sequence = builder.sequence
                        let frames = builder.frames(.requestConfig(keys))
                        for offset in frames.indices { equalizerReads.insert(sequence &+ UInt8(offset)) }
                        output.outgoing += frames
                    }
                }
                output.events.append(.commandAcknowledged(message.opcode))
            } else {
                output.events.append(.unhandled(message))
            }
        case .unknown:
            output.events.append(.unhandled(message))
        }
    }
}
