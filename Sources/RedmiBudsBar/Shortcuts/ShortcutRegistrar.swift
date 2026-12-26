import Carbon

@MainActor
protocol ShortcutRegistering: AnyObject {
    func start(onEvent: @escaping (ShortcutAction, Bool) -> Void) -> Bool
    func register(_ key: ShortcutKey, for action: ShortcutAction) -> Bool
    func unregister(_ action: ShortcutAction)
    func stop()
}

/// Registers only explicit combinations with macOS. No keyboard tap or Accessibility permission.
@MainActor
final class CarbonShortcutRegistrar: ShortcutRegistering {
    private var handler: EventHandlerRef?
    private var registrations: [ShortcutAction: EventHotKeyRef] = [:]
    private var onEvent: ((ShortcutAction, Bool) -> Void)?

    func start(onEvent: @escaping (ShortcutAction, Bool) -> Void) -> Bool {
        if handler != nil { return true }
        self.onEvent = onEvent
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let status = types.withUnsafeMutableBufferPointer { specs in
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == 0x52424253, let action = ShortcutAction(rawValue: id.id)
                else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated {
                    Unmanaged<CarbonShortcutRegistrar>.fromOpaque(context).takeUnretainedValue().onEvent?(action, pressed)
                }
                return noErr
            }, specs.count, specs.baseAddress, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        return status == noErr
    }

    func register(_ key: ShortcutKey, for action: ShortcutAction) -> Bool {
        guard handler != nil && registrations[action] == nil else { return false }
        var registration: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x52424253, id: action.rawValue)
        guard RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(),
                                  OptionBits(kEventHotKeyExclusive), &registration) == noErr, let registration else { return false }
        registrations[action] = registration
        return true
    }

    func unregister(_ action: ShortcutAction) {
        if let ref = registrations.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
    }

    func stop() {
        for action in ShortcutAction.allCases { unregister(action) }
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        onEvent = nil
    }
}
