import BudsProtocol
import Foundation
import Testing
@testable import RedmiBudsBar

@MainActor private final class NoiseShortcutHarness {
    private let transport = RFCOMMTransport()
    private let preferences: NoiseShortcutPreferences
    private var frames: [[UInt8]] = []
    var feedback: [String] = []
    var acceptsWrites = true
    lazy var model = BudsViewModel(transport: transport, monitorConnections: false,
                                   noiseShortcutPreferences: preferences) { [unowned self] bytes in
        self.frames.append(bytes)
        return self.acceptsWrites
    }

    init(_ preferences: NoiseShortcutPreferences) {
        self.preferences = preferences
        model.shortcutFeedback = { [weak self] message in self?.feedback.append(message) }
    }

    var sentModes: [AmbientSoundMode] {
        var decoder = FrameDecoder()
        return frames.flatMap { decoder.feed($0) }
            .filter { $0.opcode == .anc && $0.payload.prefix(2) == [0x02, 0x04] }
            .compactMap { $0.payload.last.flatMap(AmbientSoundMode.init(rawValue:)) }
    }

    func connect(modelName: String) {
        receive(Message(type: .earbudsRequest, opcode: .authConfirm, sequence: 0))
        let name = Array(modelName.utf8)
        receive(Message(type: .response, opcode: .getDeviceInfo, sequence: 0,
                        payload: [UInt8(name.count + 1), 0] + name))
    }

    func report(_ mode: AmbientSoundMode) {
        reportRawMode(mode.rawValue)
    }

    func reportRawMode(_ mode: UInt8) {
        receive(Message(type: .response, opcode: .getDeviceRunInfo, sequence: 0, payload: [2, 9, mode]))
    }

    func disconnect() { transport.onEvent?(.closed) }
    private func receive(_ message: Message) { transport.onEvent?(.data(message.encode())) }
}

@Test @MainActor func noiseShortcutReadsAndWritesItsPairWithoutChangingTheHotkey() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let key = fixture.event("n", code: 45)
    fixture.record(.noiseMode, key)
    let keyData = fixture.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey)

    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    #expect(preferences.pair == .noiseCancellingTransparency)
    preferences.select(.noiseCancellingOff, supportedModes: [.noiseCancelling, .transparency]) // reject unavailable Off
    #expect(preferences.pair == .noiseCancellingTransparency)
    #expect(fixture.defaults.object(forKey: NoiseShortcutPreferences.defaultsKey) == nil)

    preferences.select(.transparencyOff, supportedModes: AmbientSoundMode.allCases)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).pair == .transparencyOff)
    #expect(fixture.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey) == keyData)
    #expect(fixture.registrar.registered[.noiseMode]?.keyCode == 45)

    fixture.defaults.set("unknown-future-pair", forKey: NoiseShortcutPreferences.defaultsKey)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).pair == .default)
    #expect(fixture.defaults.string(forKey: NoiseShortcutPreferences.defaultsKey) == "unknown-future-pair")
}

@Test @MainActor func noiseShortcutUsesUpdatedPairOnNextPressAndWaitsForReadback() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    let h = NoiseShortcutHarness(preferences)
    h.connect(modelName: "Redmi Buds 6 Lite")
    #expect(h.model.noiseShortcutSupportedModes == AmbientSoundMode.allCases)
    h.report(.off)

    let key = fixture.event("n", code: 45)
    fixture.record(.noiseMode, key)
    fixture.registrar.events?(.noiseMode, false) // release the recording stroke
    fixture.shortcuts.onPress = { action in
        if action == .noiseMode { h.model.toggleNoiseModeFromShortcut() }
    }
    func press() {
        fixture.registrar.events?(.noiseMode, true)
        fixture.registrar.events?(.noiseMode, false)
    }

    press() // untouched preference: Off enters the pair at ANC
    #expect(h.sentModes == [.noiseCancelling])
    #expect(h.model.state.noiseMode == .off && h.feedback.isEmpty)
    press() // first request pending; no duplicate or optimistic toggle
    #expect(h.sentModes.count == 1)
    h.report(.noiseCancelling)
    #expect(h.feedback.last == AmbientSoundMode.noiseCancelling.title)

    preferences.select(.transparencyOff, supportedModes: AmbientSoundMode.allCases)
    #expect(h.sentModes.count == 1) // changing the picker sends no device command
    press() // ANC is now the supported third mode, so enter the pair at Transparency
    #expect(h.sentModes == [.noiseCancelling, .transparency])
    h.report(.transparency)
    press()
    #expect(h.sentModes == [.noiseCancelling, .transparency, .off])
    h.report(.off)
    #expect(h.feedback.last == AmbientSoundMode.off.title)
    press()
    #expect(h.sentModes == [.noiseCancelling, .transparency, .off, .transparency])
    h.disconnect()
}

@Test @MainActor func noiseShortcutDoesNotWriteOfflineUnknownOrOnAnIncompatibleModel() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    preferences.select(.transparencyOff, supportedModes: AmbientSoundMode.allCases)
    let h = NoiseShortcutHarness(preferences)
    #expect(h.model.noiseShortcutSupportedModes == nil)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.feedback.last == tr("Earbuds disconnected"))

    h.connect(modelName: "Redmi Buds 6 Lite")
    h.reportRawMode(0xff)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.model.state.noiseMode == nil)
    #expect(h.feedback.last == tr("Noise mode shortcut unavailable"))
    #expect(h.sentModes.isEmpty)

    h.disconnect()
    h.connect(modelName: "Redmi Buds 6 Active")
    #expect(h.model.noiseShortcutSupportedModes == [])
    h.report(.off)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes.isEmpty)
    #expect(h.feedback.last == tr("The selected modes aren't available on these earbuds."))
    #expect(preferences.pair == .transparencyOff)

    h.disconnect()
    h.connect(modelName: "Redmi Buds 6 Lite")
    h.report(.off)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.transparency])
    h.disconnect()
}

@Test @MainActor func noiseShortcutWriteFailureDoesNotPretendModeChanged() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    preferences.select(.noiseCancellingOff, supportedModes: AmbientSoundMode.allCases)
    let h = NoiseShortcutHarness(preferences)
    h.connect(modelName: "Redmi Buds 6 Lite")
    h.report(.noiseCancelling)
    h.acceptsWrites = false
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.off])
    #expect(h.model.state.noiseMode == .noiseCancelling)
    #expect(h.model.noiseModeChange == .failed)
    #expect(h.feedback.last == tr("Could not send a command to the earbuds."))
    h.acceptsWrites = true
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.off, .off])
    h.report(.off)
    #expect(h.model.state.noiseMode == .off)
    #expect(h.feedback.last == AmbientSoundMode.off.title)
}
