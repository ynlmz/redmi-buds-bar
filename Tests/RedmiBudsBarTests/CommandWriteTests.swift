import Testing
import BudsProtocol
@testable import RedmiBudsBar

@MainActor private final class CommandHarness {
    let transport = RFCOMMTransport()
    var accept = true
    var frames: [[UInt8]] = []
    lazy var model = BudsViewModel(transport: transport, monitorConnections: false) { [unowned self] frame in
        self.frames.append(frame)
        return self.accept
    }
    func receive(_ message: Message) { transport.onEvent?(.data(message.encode())) }
    func connect() {
        _ = model
        receive(Message(type: .earbudsRequest, opcode: .authConfirm, sequence: 0))
        frames.removeAll()
    }
}

@Test @MainActor func settingsOnlyChangeOnDeviceReadback() {
    let h = CommandHarness()
    h.connect()
    #expect(h.model.connection == .connected)
    h.receive(Message(type: .response, opcode: .getConfig, sequence: 0, payload: [3, 0, 3, 0]))
    #expect(h.model.state.autoAnswer == false)
    h.accept = false
    h.model.setAutoAnswer(true)
    #expect(h.frames.count == 1)
    #expect(h.model.commandError != nil && h.model.state.autoAnswer == false)
    h.accept = true
    h.model.setAutoAnswer(true)
    #expect(h.frames.count == 3 && h.model.commandError == nil && h.model.state.autoAnswer == false)
    h.receive(Message(type: .response, opcode: .getConfig, sequence: 1, payload: [3, 0, 3, 1]))
    #expect(h.model.state.autoAnswer == true)
}

@Test @MainActor func rejectedANCAndEQWritesFailWithoutChangingConfirmedState() {
    let h = CommandHarness()
    h.connect()
    h.accept = false
    h.model.setNoiseMode(.transparency)
    #expect(h.model.noiseModeChange == .failed && h.model.state.noiseMode == nil)
    h.model.setEqualizerPreset(.treble)
    #expect(h.model.equalizerChangeFailed && h.model.equalizerApplyingTitle == nil)
    #expect(h.model.state.equalizerPreset != .treble)
}

@Test @MainActor func unrelatedWriteFailureDoesNotClearPendingEqualizer() {
    let h = CommandHarness()
    h.connect()
    h.model.setEqualizerPreset(.treble)
    let eqSequence = h.frames.last![7]
    h.accept = false
    h.model.setAutoAnswer(true)
    #expect(!h.model.equalizerChangeFailed && h.model.equalizerApplyingTitle != nil)
    h.accept = true
    h.receive(Message(type: .response, opcode: .setConfig, sequence: eqSequence))
    let readSequence = h.frames.last![7]
    h.receive(Message(type: .response, opcode: .getConfig, sequence: readSequence, payload: [3,0,7,6]))
    #expect(h.model.state.equalizerPreset == .treble && h.model.equalizerApplyingTitle == nil)
}
