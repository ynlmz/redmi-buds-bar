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

    func reportPartialRunInfo() {
        receive(Message(type: .response, opcode: .getDeviceRunInfo, sequence: 0, payload: [2, 10, 0]))
    }

    func acknowledgeNoiseCommand() {
        receive(Message(type: .response, opcode: .anc, sequence: 0))
    }

    func disconnect() { transport.onEvent?(.closed) }
    private func receive(_ message: Message) { transport.onEvent?(.data(message.encode())) }
}

@Test @MainActor func noiseCycleMigratesEachLegacyPairAndNeverChangesTheHotkey() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let key = fixture.event("n", code: 45)
    fixture.record(.noiseMode, key)
    let keyData = fixture.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).cycle == .default)

    for pair in NoiseShortcutPair.allCases {
        fixture.defaults.set(pair.rawValue, forKey: NoiseShortcutPreferences.legacyDefaultsKey)
        let migrated = NoiseShortcutPreferences(defaults: fixture.defaults)
        #expect(migrated.cycle.selectedModes == [pair.first, pair.second])
        #expect(fixture.defaults.object(forKey: NoiseShortcutPreferences.defaultsKey) == nil)
        #expect(fixture.defaults.string(forKey: NoiseShortcutPreferences.legacyDefaultsKey) == pair.rawValue)
    }

    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    preferences.setMode(.noiseCancelling, selected: true, supportedModes: [.transparency, .off])
    preferences.setMode(.off, selected: false, supportedModes: AmbientSoundMode.allCases)
    #expect(fixture.defaults.object(forKey: NoiseShortcutPreferences.defaultsKey) == nil)

    preferences.setMode(.noiseCancelling, selected: true, supportedModes: AmbientSoundMode.allCases)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).cycle.selectedModes == Set(AmbientSoundMode.allCases))
    #expect(fixture.defaults.array(forKey: NoiseShortcutPreferences.defaultsKey) as? [Int] == [1, 0, 2])
    preferences.setMode(.noiseCancelling, selected: false, supportedModes: AmbientSoundMode.allCases)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).cycle.selectedModes == [.off, .transparency])
    #expect(fixture.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey) == keyData)
    #expect(fixture.defaults.string(forKey: NoiseShortcutPreferences.legacyDefaultsKey) == "transparency-off")
    fixture.shortcuts.stop()
    fixture.shortcuts.start(powerAvailable: true)
    #expect(fixture.registrar.registered[.noiseMode]?.keyCode == 45)
}

@Test @MainActor func malformedCycleFallsBackWithoutRewritingPreferences() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    fixture.defaults.set("noise-cancelling-off", forKey: NoiseShortcutPreferences.legacyDefaultsKey)
    for malformed in [[], [1], [1, 1, 2], [0, 2, 255], [-1, 2, 0], [256, 0]] {
        fixture.defaults.set(malformed, forKey: NoiseShortcutPreferences.defaultsKey)
        #expect(NoiseShortcutPreferences(defaults: fixture.defaults).cycle.selectedModes == [.noiseCancelling, .off])
        #expect(fixture.defaults.array(forKey: NoiseShortcutPreferences.defaultsKey) as? [Int] == malformed)
    }
    fixture.defaults.set("unknown-future-pair", forKey: NoiseShortcutPreferences.legacyDefaultsKey)
    #expect(NoiseShortcutPreferences(defaults: fixture.defaults).cycle == .default)
    #expect(fixture.defaults.string(forKey: NoiseShortcutPreferences.legacyDefaultsKey) == "unknown-future-pair")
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

    preferences.setMode(.off, selected: true, supportedModes: AmbientSoundMode.allCases)
    preferences.setMode(.noiseCancelling, selected: false, supportedModes: AmbientSoundMode.allCases)
    #expect(h.sentModes.count == 1) // changing the chooser sends no device command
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
    fixture.defaults.set("transparency-off", forKey: NoiseShortcutPreferences.legacyDefaultsKey)
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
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
    #expect(preferences.cycle.selectedModes == [.transparency, .off])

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
    fixture.defaults.set("noise-cancelling-off", forKey: NoiseShortcutPreferences.legacyDefaultsKey)
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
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


@Test @MainActor func realHotkeyRoutesAllThreeInOrderAndOnlyAdvancesAfterEarbudReadback() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    preferences.setMode(.off, selected: true, supportedModes: AmbientSoundMode.allCases)
    let h = NoiseShortcutHarness(preferences)
    h.connect(modelName: "Redmi Buds 6 Lite")
    h.report(.noiseCancelling)

    fixture.record(.noiseMode, fixture.event("n", code: 45))
    fixture.registrar.events?(.noiseMode, false)
    fixture.shortcuts.onPress = { action in
        if action == .noiseMode { h.model.toggleNoiseModeFromShortcut() }
    }
    func press() {
        fixture.registrar.events?(.noiseMode, true)
        fixture.registrar.events?(.noiseMode, true) // key held
        fixture.registrar.events?(.noiseMode, false)
    }
    let expected: [AmbientSoundMode] = [.off, .transparency, .noiseCancelling, .off]
    for (step, target) in expected.enumerated() {
        let previous = h.model.state.noiseMode
        press()
        h.acknowledgeNoiseCommand()
        h.reportPartialRunInfo()
        press()
        #expect(h.sentModes == Array(expected.prefix(step + 1)))
        #expect(h.model.state.noiseMode == previous)
        #expect(h.feedback.count == step)
        h.report(target)
        #expect(h.model.state.noiseMode == target)
        #expect(h.feedback.last == target.title)
    }
    h.disconnect()
}

@Test @MainActor func unknownActiveModeAndReconnectDoNotReuseStaleReadback() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let h = NoiseShortcutHarness(NoiseShortcutPreferences(defaults: fixture.defaults))
    h.connect(modelName: "Redmi Buds 6 Lite")
    h.report(.noiseCancelling)
    h.reportPartialRunInfo()
    #expect(h.model.state.noiseMode == .noiseCancelling) // omitted field isn't an unknown mode
    h.reportRawMode(0xff)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.model.state.noiseMode == nil)
    #expect(h.sentModes.isEmpty && h.feedback.last == tr("Noise mode shortcut unavailable"))
    h.report(.noiseCancelling)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.transparency])
    h.disconnect() // pending transition must not carry across a new connection
    #expect(h.model.noiseModeChange == .idle && h.feedback.last == tr("Earbuds disconnected"))
    h.connect(modelName: "Redmi Buds 6 Lite")
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.transparency] && h.model.state.noiseMode == nil)
    h.report(.noiseCancelling)
    h.model.toggleNoiseModeFromShortcut()
    #expect(h.sentModes == [.transparency, .transparency])
    h.report(.transparency)
    #expect(h.feedback.last == AmbientSoundMode.transparency.title)
}
