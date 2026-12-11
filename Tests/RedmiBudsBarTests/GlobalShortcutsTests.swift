import AppKit
import Carbon
import Foundation
import Testing
@testable import RedmiBudsBar

@MainActor final class RecordingRegistrar: ShortcutRegistering {
    var canStart = true
    var unavailable: Set<UInt32> = []
    var registered: [ShortcutAction: ShortcutKey] = [:]
    var events: ((ShortcutAction, Bool) -> Void)?
    func start(onEvent: @escaping (ShortcutAction, Bool) -> Void) -> Bool {
        events = onEvent; return canStart
    }
    func register(_ key: ShortcutKey, for action: ShortcutAction) -> Bool {
        guard !unavailable.contains(key.keyCode), registered[action] == nil,
              !registered.values.contains(where: { $0.matches(key) }) else { return false }
        registered[action] = key
        return true
    }
    func unregister(_ action: ShortcutAction) { registered.removeValue(forKey: action) }
    func stop() { registered.removeAll(); events = nil }
}

@MainActor struct ShortcutsFixture {
    let defaults: UserDefaults
    let registrar = RecordingRegistrar()
    let shortcuts: GlobalShortcuts
    let suite: String
    init(enabled: Bool = true) {
        suite = "shortcut-test-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        shortcuts = GlobalShortcuts(registrar: registrar, defaults: defaults)
        shortcuts.start(powerAvailable: enabled)
    }

    func cleanup() { shortcuts.stop(); defaults.removePersistentDomain(forName: suite) }
    func event(_ letter: String = "b", code: UInt16 = UInt16(kVK_ANSI_B), flags: NSEvent.ModifierFlags = [.control, .option],
               type: NSEvent.EventType = .keyDown, repeatKey: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: letter, charactersIgnoringModifiers: letter,
                         isARepeat: repeatKey, keyCode: code)!
    }
    func record(_ action: ShortcutAction, _ key: NSEvent) {
        shortcuts.beginRecording(action)
        #expect(shortcuts.capture(key))
    }
}

@Test @MainActor func legacyBindingIsLoadedInPlaceAndClearDoesNotResurrectOnRelaunch() throws {
    let f = ShortcutsFixture(); defer { f.cleanup() }; f.shortcuts.stop()
    let legacy = Data(#"{"keyCode":45,"modifiers":6144,"title":"⌃⌥N"}"#.utf8)
    f.defaults.set(legacy, forKey: "globalNoiseModeShortcut")
    f.defaults.set(Data("bad".utf8), forKey: ShortcutAction.bluetoothOff.defaultsKey)
    f.shortcuts.start(powerAvailable: true)
    #expect(f.shortcuts.key(for: .noiseMode)?.title == "⌃⌥N")
    #expect(f.registrar.registered.keys.sorted(by: { $0.rawValue < $1.rawValue }) == [.noiseMode])
    #expect(f.defaults.data(forKey: "globalNoiseModeShortcut") == legacy)
    f.shortcuts.clear(.noiseMode); f.shortcuts.stop(); f.shortcuts.start(powerAvailable: true)
    #expect(f.shortcuts.key(for: .noiseMode) == nil && f.registrar.registered.isEmpty)
}

@Test @MainActor func recordingDistinguishesInternalDuplicatesFromSystemConflictsAndRestoresOnEscape() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    let b = f.event(), n = f.event("n", code: UInt16(kVK_ANSI_N))
    f.record(.bluetoothOn, b); f.record(.noiseMode, n)
    let old = f.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey)
    f.shortcuts.beginRecording(.noiseMode)
    #expect(f.registrar.registered.isEmpty)
    #expect(f.shortcuts.capture(f.event("x", code: UInt16(kVK_ANSI_B)))) // same physical combination, different rendering
    #expect(f.shortcuts.issues[.noiseMode] == .duplicate(.bluetoothOn))
    f.registrar.unavailable.insert(UInt32(kVK_ANSI_K))
    #expect(f.shortcuts.capture(f.event("k", code: UInt16(kVK_ANSI_K))))
    #expect(f.shortcuts.issues[.noiseMode] == .unavailable)
    #expect(f.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey) == old)
    #expect(f.shortcuts.capture(f.event("", code: UInt16(kVK_Escape), flags: [])))
    #expect(f.shortcuts.recording == nil && f.shortcuts.issues[.noiseMode] == nil)
    #expect(f.registrar.registered.count == 2 && f.registrar.registered[.noiseMode]?.title == "⌃⌥N")
}

@Test @MainActor func recorderRejectsBareKeysAndStandardCommandsWithoutStealingOrSavingThem() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    f.shortcuts.beginRecording(.bluetoothOff)
    #expect(f.shortcuts.capture(f.event("c", flags: [])))
    #expect(f.shortcuts.issues[.bluetoothOff] == .invalid)
    #expect(f.shortcuts.capture(f.event("c", code: UInt16(kVK_ANSI_C), flags: [.command])))
    #expect(f.shortcuts.issues[.bluetoothOff] == .standardCommand)
    #expect(!f.shortcuts.capture(f.event(type: .keyUp)))
    #expect(f.shortcuts.capture(f.event(repeatKey: true)))
    #expect(f.shortcuts.key(for: .bluetoothOff) == nil && f.registrar.registered.isEmpty)
    f.shortcuts.cancelRecording()
}

@Test @MainActor func registeredKeysRouteToTheirOwnActionsAndFireOncePerPressNotWhileRecording() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    let keys: [(ShortcutAction, String, UInt16)] = [
        (.bluetoothOn, "b", UInt16(kVK_ANSI_B)), (.bluetoothOff, "j", UInt16(kVK_ANSI_J)),
        (.bluetoothToggle, "k", UInt16(kVK_ANSI_K)), (.noiseMode, "n", UInt16(kVK_ANSI_N))
    ]
    var presses: [ShortcutAction] = []
    f.shortcuts.onPress = { presses.append($0) }
    for (action, char, code) in keys {
        f.record(action, f.event(char, code: code))
        f.registrar.events?(action, true) // still-held recording stroke
        f.shortcuts.releaseRecordingKey(f.event(char, code: code, type: .keyUp))
    }
    #expect(presses.isEmpty && f.registrar.registered.count == 4)
    for (action, _, _) in keys {
        f.registrar.events?(action, true); f.registrar.events?(action, true)
        f.registrar.events?(action, false); f.registrar.events?(action, true); f.registrar.events?(action, false)
    }
    #expect(presses == keys.flatMap { [$0.0, $0.0] })
    f.shortcuts.beginRecording(.bluetoothToggle); f.registrar.events?(.noiseMode, true)
    #expect(presses.count == 8)
    f.shortcuts.cancelRecording()
    f.shortcuts.stop(); f.shortcuts.start(powerAvailable: true)
    #expect(f.registrar.registered.count == 4)
}

@Test @MainActor func turningPowerFeatureOffReleasesOnlyPowerBindingsWithoutLosingAssignments() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    f.record(.noiseMode, f.event("n", code: UInt16(kVK_ANSI_N)))
    f.record(.bluetoothOff, f.event())
    f.shortcuts.setPowerAvailable(false)
    #expect(f.registrar.registered.count == 1 && f.registrar.registered[.noiseMode] != nil)
    #expect(f.shortcuts.key(for: .bluetoothOff) != nil)
    var presses = 0; f.shortcuts.onPress = { _ in presses += 1 }
    f.registrar.events?(.bluetoothOff, true); #expect(presses == 0)
    f.record(.bluetoothOn, f.event("j", code: UInt16(kVK_ANSI_J)))
    #expect(f.registrar.registered.count == 1)
    f.shortcuts.setPowerAvailable(true)
    #expect(f.registrar.registered.count == 3)
    f.shortcuts.clear(.bluetoothOn); f.shortcuts.stop(); f.shortcuts.start(powerAvailable: false)
    #expect(f.shortcuts.key(for: .bluetoothOn) == nil && f.shortcuts.key(for: .bluetoothOff) != nil)
    #expect(f.registrar.registered.count == 1)
}

@Test @MainActor func failedHandlerDoesNotListenAndRestoresUnchangedSavedBindingOnNextStart() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    f.record(.noiseMode, f.event()); f.shortcuts.stop()
    f.registrar.canStart = false
    f.shortcuts.start(powerAvailable: true)
    #expect(!f.shortcuts.isReady && f.registrar.registered.isEmpty)
    f.shortcuts.beginRecording(.noiseMode); #expect(f.shortcuts.recording == nil)
    f.registrar.canStart = true; f.shortcuts.start(powerAvailable: true)
    #expect(f.shortcuts.isReady && f.registrar.registered[.noiseMode] != nil)
}

@Test @MainActor func duplicateOrDamagedSavedKeysNeverClaimTwoActionsAndClearingUnblocksTheOther() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    f.record(.noiseMode, f.event()); let data = f.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey)
    f.defaults.set(data, forKey: ShortcutAction.bluetoothToggle.defaultsKey)
    f.defaults.set(Data(#"{"keyCode":9999,"modifiers":0,"title":""}"#.utf8), forKey: ShortcutAction.bluetoothOn.defaultsKey)
    f.shortcuts.stop(); f.shortcuts.start(powerAvailable: true)
    #expect(f.registrar.registered.count == 1 && f.registrar.registered[.noiseMode] != nil)
    #expect(f.shortcuts.issues[.bluetoothToggle] == .duplicate(.noiseMode))
    #expect(f.shortcuts.key(for: .bluetoothOn) == nil)
    f.shortcuts.clear(.noiseMode)
    #expect(f.registrar.registered[.bluetoothToggle] != nil && f.shortcuts.issues[.bluetoothToggle] == nil)
}
