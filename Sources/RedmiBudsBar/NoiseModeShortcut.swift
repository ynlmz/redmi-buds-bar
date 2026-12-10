import AppKit
import Carbon
import Observation

private struct ShortcutKey: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let title: String

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option),
              let key = event.charactersIgnoringModifiers,
              key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        keyCode = UInt32(event.keyCode)
        var mask: UInt32 = 0
        var symbols = ""
        for (flag, carbon, symbol) in [
            (NSEvent.ModifierFlags.control, controlKey, "⌃"),
            (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
        ] where flags.contains(flag) {
            mask |= UInt32(carbon)
            symbols += symbol
        }
        modifiers = mask
        title = symbols + (key == " " ? "␣" : key.uppercased())
    }
}

/// Register just this combination with macOS; no global key listener or Accessibility permission.
@MainActor
@Observable
final class NoiseModeShortcut {
    private static let defaultsKey = "globalNoiseModeShortcut"
    private var key: ShortcutKey?
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var isHeld = false
    private(set) var isRecording = false
    private(set) var error: String?
    var onPress: (() -> Void)?
    var shortcutTitle: String? { key?.title }

    func start() {
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = types.withUnsafeMutableBufferPointer { specs in
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == 0x52424253, id.id == 1 else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated {
                    Unmanaged<NoiseModeShortcut>.fromOpaque(context).takeUnretainedValue().handle(pressed: pressed)
                }
                return noErr
            }, specs.count, specs.baseAddress, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        if status != noErr { error = "Global shortcuts are unavailable."; return }
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode(ShortcutKey.self, from: data) {
            key = saved
            if !register(saved) { error = "That shortcut is unavailable. Try a different combination." }
        }
    }

    func stop() {
        unregister()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    func beginRecording() {
        guard handler != nil else { return }
        unregister()
        isRecording = true
        error = nil
    }

    func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        error = nil
        if let key, !register(key) { error = "That shortcut is unavailable. Try a different combination." }
    }

    func clear() {
        unregister()
        isRecording = false
        error = nil
        key = nil
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
    }

    /// Called only for local events while the Settings panel is recording.
    func capture(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        if event.keyCode == UInt16(kVK_Escape) { cancelRecording(); return true }
        guard !event.isARepeat else { return true }
        guard let candidate = ShortcutKey(event: event) else {
            error = "Use Control, Option, or Command plus a character key."
            return true
        }
        guard let data = try? JSONEncoder().encode(candidate), register(candidate) else {
            error = "That shortcut is unavailable. Try a different combination."
            return true
        }
        key = candidate
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        isRecording = false
        error = nil
        // Recording occurs on key down; the recording keystroke itself must not toggle the mode.
        isHeld = true
        return true
    }

    private func register(_ key: ShortcutKey) -> Bool {
        let id = EventHotKeyID(signature: 0x52424253, id: 1)
        return RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(),
                                   OptionBits(kEventHotKeyExclusive), &registration) == noErr
    }

    private func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        isHeld = false
    }

    func releaseRecordingKey(_ event: NSEvent) {
        if event.type == .keyUp, let key, UInt32(event.keyCode) == key.keyCode { isHeld = false }
    }

    private func handle(pressed: Bool) {
        guard pressed else { isHeld = false; return }
        guard !isHeld, !isRecording else { return }
        isHeld = true
        onPress?()
    }
}
