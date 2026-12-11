import Foundation
import Testing
@testable import RedmiBudsBar

@Test @MainActor func shortcutsSendOnlyRealTransitionsAndGiveFeedbackOnlyAfterConfirmation() async {
    var actual: Bool? = true
    var writes: [Bool] = [], messages: [String] = []
    let menu = BluetoothDeviceMenu(powerOptIn: { true }, hasPowerHelper: { true }, runPower: { on in writes.append(on); return true })
    menu.readPowerOnce = { actual }
    menu.power = { actual }
    menu.performPowerShortcut(.bluetoothOn) { messages.append($0) }
    #expect(writes.isEmpty && messages == [tr("Bluetooth is on")])
    messages = []
    for (action, desired) in [(ShortcutAction.bluetoothOff, false), (.bluetoothOn, true), (.bluetoothToggle, false), (.bluetoothToggle, true)] {
        let prior = writes.count
        menu.performPowerShortcut(action) { messages.append($0) }
        menu.performPowerShortcut(.bluetoothToggle) { _ in Issue.record("No second in-flight command") }
        for _ in 0..<200 where writes.count == prior { await Task.yield() }
        #expect(menu.powerControl.target == desired && writes.last == desired)
        #expect(messages.isEmpty)
        actual = desired; menu.updatePower()
        #expect(messages == [desired ? tr("Bluetooth is on") : tr("Bluetooth is off")])
        messages = []
    }
    #expect(writes == [false, true, false, true])
}

@Test @MainActor func noShortcutWriteWhenDisabledMissingHelperUnknownStateOrDeviceRequestPending() {
    var enabled = false, available = true, reads = 0
    let menu = BluetoothDeviceMenu(powerOptIn: { enabled }, hasPowerHelper: { available },
                                  runPower: { _ in Issue.record("No real transition expected"); return false })
    menu.readPowerOnce = { reads += 1; return nil }
    var feedback: [String] = []
    let append: (String) -> Void = { feedback.append($0) }
    menu.performPowerShortcut(.bluetoothToggle, feedback: append)
    enabled = true; available = false
    menu.performPowerShortcut(.bluetoothOff, feedback: append)
    #expect(feedback.count == 2 && reads == 0)
    available = true; menu.performPowerShortcut(.bluetoothToggle, feedback: append)
    #expect(feedback.last == tr("Bluetooth status unavailable") && reads == 1)
    #expect(menu.requests.begin(.init(id: "fixture", connect: false), powered: true, supported: true, connected: true))
    menu.performPowerShortcut(.bluetoothToggle, feedback: append)
    menu.performPowerShortcut(.noiseMode, feedback: append)
    #expect(reads == 1 && menu.powerControl.target == nil)
}

@Test @MainActor func failedHelperNeverReportsPowerChangeFromShortcut() async {
    let menu = BluetoothDeviceMenu(powerOptIn: { true }, hasPowerHelper: { true }, runPower: { _ in false })
    menu.readPowerOnce = { true }
    var result: String?
    menu.performPowerShortcut(.bluetoothOff) { result = $0 }
    for _ in 0..<200 where result == nil { await Task.yield() }
    #expect(result == tr("Bluetooth power command failed. Use Bluetooth Settings."))
    #expect(menu.powerControl.failure == .helper && menu.powerControl.target == nil)
}
