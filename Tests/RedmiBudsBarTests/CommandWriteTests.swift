import Testing
import BudsProtocol
@testable import RedmiBudsBar

@MainActor private final class CommandHarness {
    let transport = RFCOMMTransport()
    var accept = true
    var accepts: [Bool] = []
    var frames: [[UInt8]] = []
    lazy var model = BudsViewModel(transport: transport, monitorConnections: false) { [unowned self] frame in
        self.frames.append(frame)
        return self.accepts.isEmpty ? self.accept : self.accepts.removeFirst()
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

@Test @MainActor func queuedPresetSurvivesRejectedCustomCurveStage() {
    let h = CommandHarness()
    h.connect()
    let name = Array("Redmi Buds 6 Lite".utf8)
    h.receive(Message(type: .response, opcode: .getDeviceInfo, sequence: 0,
                      payload: [UInt8(name.count + 1), 0] + name))
    h.model.applyCustomCurve(.flat)
    #expect(h.model.equalizerApplyingTitle != nil)
    let slot = h.frames.last![7]
    h.model.setEqualizerPreset(.bass)
    h.accepts = [false, true] // custom curve fails; queued firmware preset succeeds
    h.receive(Message(type: .response, opcode: .setConfig, sequence: slot))
    #expect(h.accepts.isEmpty && !h.model.equalizerChangeFailed)
    let preset = h.frames.last![7]
    h.receive(Message(type: .response, opcode: .setConfig, sequence: preset))
    h.receive(Message(type: .response, opcode: .getConfig, sequence: h.frames.last![7],
                      payload: [3, 0, 7, EqualizerPreset.bass.rawValue]))
    #expect(h.model.state.equalizerPreset == .bass && h.model.equalizerApplyingTitle == nil)
}

@Test @MainActor func findTracksAcceptedStopWhenSubsequentStartFails() {
    let h = CommandHarness()
    h.connect()
    h.model.toggleFind(.left)
    #expect(h.model.findingTarget == .left)
    h.accepts = [true, false]
    h.model.toggleFind(.right)
    #expect(h.model.findingTarget == nil && h.model.commandError != nil)
}

@Test @MainActor func choosingTheActiveNoiseModeDismissesAnEarlierFailure() {
    let h = CommandHarness()
    h.connect()
    h.receive(Message(type: .response, opcode: .getDeviceRunInfo, sequence: 0, payload: [2, 9, 0]))
    h.accept = false
    h.model.setNoiseMode(.transparency)
    #expect(h.model.noiseModeChange == .failed)
    h.accept = true
    h.frames.removeAll()
    h.model.setNoiseMode(.off)
    #expect(h.model.noiseModeChange == .idle && h.frames.isEmpty)
}

@Test @MainActor func aLaterEqualizerReportReplacesAnEarlierFailure() {
    let h = CommandHarness()
    h.connect()
    h.accept = false
    h.model.setEqualizerPreset(.treble)
    #expect(h.model.equalizerChangeFailed)
    h.accept = true
    let unrelated = Message(type: .earbudsNotify, opcode: .notifyConfig, sequence: 1, payload: [3, 0, 3, 1])
    h.receive(unrelated)
    #expect(h.model.equalizerChangeFailed)
    h.receive(Message(type: .earbudsNotify, opcode: .notifyConfig, sequence: 2,
                      payload: [3, 0, 7, EqualizerPreset.bass.rawValue]))
    #expect(h.model.state.equalizerPreset == .bass && !h.model.equalizerChangeFailed)
}
