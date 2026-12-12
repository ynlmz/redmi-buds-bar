import AppKit
import Carbon
import Testing
@testable import RedmiBudsBar

/// Targets only this test process's Carbon handler, never a real user keystroke or radio.
@Test(.enabled(if: ProcessInfo.processInfo.environment["REDMI_BUDS_TEST_NATIVE_HOTKEY"] == "1"))
@MainActor func actualCarbonBackendRoutesPressedAndReleasedAndFreesItsRegistration() throws {
    _ = NSApplication.shared
    let first = CarbonShortcutRegistrar(), second = CarbonShortcutRegistrar()
    defer { first.stop(); second.stop() }
    var received: [Bool] = []
    #expect(first.start { action, pressed in if action == .bluetoothToggle { received.append(pressed) } })
    let key = ShortcutKey(keyCode: UInt32(kVK_ANSI_Semicolon), modifiers: UInt32(controlKey | optionKey | cmdKey | shiftKey), title: "⌃⌥⇧⌘;")
    try #require(first.register(key, for: .bluetoothToggle))
    for kind in [kEventHotKeyPressed, kEventHotKeyReleased] {
        var eventRef: EventRef?
        let created = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), GetCurrentEventTime(), 0, &eventRef)
        try #require(created == noErr)
        let event = try #require(eventRef)
        defer { ReleaseEvent(event) }
        var id = EventHotKeyID(signature: 0x52424253, id: ShortcutAction.bluetoothToggle.rawValue)
        #expect(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  MemoryLayout<EventHotKeyID>.size, &id) == noErr)
        #expect(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
    }
    #expect(received == [true, false])
    first.stop()
    #expect(second.start { _, _ in })
    #expect(second.register(key, for: .noiseMode))
}
