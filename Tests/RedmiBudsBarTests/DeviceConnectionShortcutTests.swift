import AppKit
import Carbon
import IOBluetooth
import SwiftUI
import Testing
@testable import RedmiBudsBar

private func audio(_ id: String, _ name: String = "Buds", connected: Bool = false,
                   supported: Bool = true) -> BluetoothMenuDevice {
    BluetoothMenuDevice(id: id, name: name, connected: connected, supported: supported)
}

/// Each endpoint is fake; even when rendered or invoked by the fake hotkey registrar
/// this fixture cannot switch the Mac's Bluetooth power or change a real link.
@MainActor private final class AudioFixture {
    let keys: ShortcutsFixture
    var timeout: Duration = .seconds(12)
    var instant = ContinuousClock.now
    var events: [DeviceShortcutFeedback] = []
    var immediateReply: Bool?
    var devices: [BluetoothMenuDevice] = []
    var authPower: Bool? = true, reads = 0
    var inventoryReads = 0
    var opened: [String] = [], closed: [String] = [], allowed: [String] = [], paused: [String] = []
    var notices: [String] = [], opens: [ConnectionReceiver] = []
    var openResult = kIOReturnSuccess, closeResult = kIOReturnSuccess

    lazy var menu: BluetoothDeviceMenu = {
        let controller = BluetoothDeviceMenu(powerOptIn: { false }, hasPowerHelper: { false },
            runPower: { _ in Issue.record("Device shortcut must never change power"); return false },
            defaults: keys.defaults, connectionTimeout: timeout, now: { [unowned self] in instant },
            pairedEndpoints: { [unowned self] in
                inventoryReads += 1
                return devices.map { row in PairedAudioEndpoint(row: row, open: { [unowned self] receiver in
                    opened.append(row.id); opens.append(receiver)
                    if let immediateReply { receiver.onResult?(immediateReply) }
                    return openResult
                }, close: { [unowned self] in closed.append(row.id); return closeResult }) }
            })
        controller.readPowerOnce = { [unowned self] in reads += 1; return authPower }
        controller.power = { nil } // an icon style with no running Bluetooth observer
        controller.allowConnection = { [unowned self] in allowed.append($0) }
        controller.beforeDisconnect = { [unowned self] in paused.append($0) }
        return controller
    }()

    init() { keys = ShortcutsFixture(enabled: false) }
    func choose(_ row: BluetoothMenuDevice?, _ action: ShortcutAction) { menu.shortcutTargets.choose(row, for: action) }
    private func record(_ event: DeviceShortcutFeedback) -> String? {
        events.append(event)
        switch event {
        case .connecting: return nil
        case .message(let text), .finishedConnecting(let text):
            notices.append(text)
            return text
        }
    }

    func press(_ action: ShortcutAction) {
        menu.performDeviceShortcut(action) { [weak self] in _ = self?.record($0) }
    }

    /// Wait for the deadline path's actual feedback, not a second, competing timeout.
    /// The test time limit still cancels the stream if the callback never arrives.
    func pressUntilFeedback(_ action: ShortcutAction, afterPress: () -> Void = {}) async throws {
        let (feedback, signal) = AsyncStream<String>.makeStream()
        var iterator = feedback.makeAsyncIterator()
        menu.performDeviceShortcut(action) { [weak self] event in
            guard let message = self?.record(event) else { return }
            signal.yield(message)
            signal.finish()
        }
        afterPress()
        let result = await iterator.next()
        try #require(result != nil)
    }

    func clean() { keys.cleanup() }
}

@Test @MainActor func deviceTargetStorageIsIndependentOptInAndNoNameRedirect() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("00-00-00-00-A1-01"), b = audio("00-00-00-00-B2-02")
    #expect(f.menu.shortcutTargets[.connectDevice] == nil)
    #expect(f.menu.shortcutTargets[.disconnectDevice] == nil)
    f.devices = [a,b]
    f.choose(a, .connectDevice); f.choose(b, .disconnectDevice)
    f.choose(audio("keyboard", supported: false), .connectDevice)
    let restored = DeviceShortcutTargets(defaults: f.keys.defaults)
    #expect(restored[.connectDevice]?.id == a.id && restored[.disconnectDevice]?.id == b.id)
    f.devices = [b] // same display name; selected A was unpaired
    f.press(.connectDevice)
    #expect(f.notices == [tr("The selected audio device is no longer available.")])
    #expect(f.opened.isEmpty && f.closed.isEmpty)
    f.choose(nil, .connectDevice)
    let cleared = DeviceShortcutTargets(defaults: f.keys.defaults)
    #expect(cleared[.connectDevice] == nil && cleared[.disconnectDevice]?.id == b.id)
}

@Test @MainActor func deviceChooserDistinguishesNamesFiltersInputAndNeverPrintsFullAddress() {
    let a = audio("E0-00-00-00-A1-01"), b = audio("E1-00-00-00-B2-02")
    let c = audio("E2-00-00-00-A1-01"), unknown = audio("missing", "Unknown", supported: false)
    #expect(!BluetoothMenuDevice.supportsActions(major: 5, minor: 1, isKnownBuds: true))
    #expect(!BluetoothMenuDevice.supportsActions(major: 1, minor: 4, isKnownBuds: false))
    #expect(!BluetoothMenuDevice.supportsActions(major: 2, minor: 0, isKnownBuds: true))
    #expect(!BluetoothMenuDevice.supportsActions(major: 4, minor: 12, isKnownBuds: true))
    #expect(BluetoothMenuDevice.supportsActions(major: 31, minor: 0, isKnownBuds: true))
    let choices = DeviceShortcutChoice.all(in: [b, unknown, a, c, a])
    #expect(Set(choices.map(\.id)) == [a.id,b.id,c.id])
    #expect(Set(choices.map(\.title)).count == 3)
    #expect(choices.contains { $0.id == b.id && $0.title == "Buds · B202" })
    #expect(choices.allSatisfy { !$0.title.contains($0.id) })
    #expect(choices == DeviceShortcutChoice.all(in: [c,b,a]))
}

@Test @MainActor func noRadioActionsForMissingTargetPowerStatusOrUnsupportedAndNoImplicitTarget() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("a", "Solo")
    f.devices = [a]; f.press(.connectDevice)
    #expect(f.reads == 0 && f.notices.last == tr("Choose an audio device in Keyboard shortcuts."))
    f.choose(a, .connectDevice); f.press(.noiseMode); f.press(.bluetoothToggle)
    #expect(f.reads == 0)
    f.authPower = nil; f.press(.connectDevice)
    #expect(f.notices.last == tr("Bluetooth status unavailable"))
    f.authPower = false; f.press(.connectDevice)
    #expect(f.notices.last == tr("Bluetooth is off"))
    f.authPower = true; f.devices = [audio(a.id, "Keyboard", supported: false)]; f.press(.connectDevice)
    #expect(f.notices.last == tr("The selected audio device is no longer available."))
    #expect(f.opened.isEmpty && f.closed.isEmpty && f.allowed.isEmpty && f.paused.isEmpty)
}

@Test @MainActor func hotkeysDispatchToSeparateStableTargetsWithoutPowerPreferenceAndConfirmOnlyOnCompletion() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A", "Pod"), b = audio("B", "Speaker", connected: true)
    f.devices = [a,b]; f.choose(a, .connectDevice); f.choose(b, .disconnectDevice)
    f.keys.shortcuts.onPress = { action in f.press(action) }
    for (action, char, key) in [(ShortcutAction.connectDevice, "j", kVK_ANSI_J), (.disconnectDevice, "k", kVK_ANSI_K)] {
        f.keys.record(action, f.keys.event(char, code: UInt16(key)))
        f.keys.shortcuts.releaseRecordingKey(f.keys.event(char, code: UInt16(key), type: .keyUp))
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty && f.notices.isEmpty)
    f.keys.shortcuts.stop(); f.keys.shortcuts.start(powerAvailable: false)
    #expect(Set(f.keys.registrar.registered.keys) == [.connectDevice, .disconnectDevice])
    f.keys.registrar.events?(.connectDevice, true); f.keys.registrar.events?(.connectDevice, true)
    f.keys.registrar.events?(.connectDevice, false)
    #expect(f.opened == [a.id] && f.notices.isEmpty)
    f.keys.registrar.events?(.disconnectDevice, true); f.keys.registrar.events?(.disconnectDevice, false)
    #expect(f.closed.isEmpty && f.notices == [tr("Another Bluetooth change is in progress.")])
    f.opens[0].onResult?(true)
    #expect(f.notices.last == tr("Connected to %@.", "Pod"))
    f.keys.registrar.events?(.disconnectDevice, true); f.keys.registrar.events?(.disconnectDevice, false)
    #expect(f.closed == [b.id] && f.paused == [b.id] && f.allowed == [a.id])
    #expect(f.notices.last == tr("Disconnected from %@.", "Speaker"))
}

@Test @MainActor func deviceShortcutConflictsNeverStealPowerNoiseSystemOrEditingShortcuts() {
    let f = ShortcutsFixture(); defer { f.cleanup() }
    f.record(.noiseMode, f.event("n", code: UInt16(kVK_ANSI_N)))
    f.record(.bluetoothToggle, f.event())
    f.record(.connectDevice, f.event("n", code: UInt16(kVK_ANSI_N)))
    #expect(f.shortcuts.issues[.connectDevice] == .duplicate(.noiseMode))
    f.record(.disconnectDevice, f.event())
    #expect(f.shortcuts.issues[.disconnectDevice] == .duplicate(.bluetoothToggle))
    f.record(.disconnectDevice, f.event("c", code: UInt16(kVK_ANSI_C), flags: .command))
    #expect(f.shortcuts.issues[.disconnectDevice] == .standardCommand)
    f.registrar.unavailable.insert(UInt32(kVK_ANSI_D))
    f.record(.connectDevice, f.event("d", code: UInt16(kVK_ANSI_D)))
    #expect(f.shortcuts.issues[.connectDevice] == .unavailable)
    #expect(f.shortcuts.key(for: .connectDevice) == nil && f.shortcuts.key(for: .disconnectDevice) == nil)
}

@Test @MainActor func connectionShortcutsAreIdempotentRecheckStateAndRecoverFromFailures() {
    let f = AudioFixture(); defer { f.clean() }
    let old = audio("A", "Old")
    f.choose(old, .connectDevice); f.choose(old, .disconnectDevice)
    f.devices = [audio("A", "Renamed", connected: true)]
    f.press(.connectDevice)
    #expect(f.notices.last == tr("%@ is already connected.", "Renamed"))
    #expect(f.opened.isEmpty && f.allowed.isEmpty)
    f.closeResult = kIOReturnError; f.press(.disconnectDevice)
    #expect(f.paused == ["A"] && f.allowed == ["A"])
    #expect(f.notices.last == tr("Could not disconnect %@.", "Renamed"))
    f.devices = [audio("A", "Renamed")]
    f.press(.disconnectDevice)
    #expect(f.notices.last == tr("%@ is already disconnected.", "Renamed")); #expect(f.closed == ["A"])
    f.openResult = kIOReturnError; f.press(.connectDevice)
    #expect(f.notices.last == tr("Could not connect to %@.", "Renamed"))
    #expect(f.menu.requests.pending == nil)
    f.openResult = kIOReturnSuccess; f.press(.connectDevice)
    f.opens[0].onResult?(true) // callback of an already-failed attempt
    #expect(f.menu.requests.pending?.id == "A")
    f.opens[1].onResult?(false); #expect(f.menu.requests.pending == nil)
}

@Test @MainActor func nativeMenuAndDeviceShortcutRespectTheSameInflightGate() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A"), b = audio("B", connected: true)
    f.devices = [a,b]; f.choose(a, .connectDevice); f.choose(b, .disconnectDevice)
    f.menu.power = { true }
    f.menu.panelDidOpen()
    f.menu.toggleMenuDevice(id: a.id)
    f.press(.disconnectDevice)
    #expect(f.opened == ["A"] && f.closed.isEmpty && f.reads == 1)
    #expect(f.notices.last == tr("Another Bluetooth change is in progress."))
    f.opens[0].onResult?(false)
    f.press(.connectDevice)
    f.menu.toggleMenuDevice(id: b.id)
    #expect(f.opened == ["A","A"] && f.closed.isEmpty)
    f.opens[1].onResult?(false)
    f.menu.powerControl.request(false, current: true, permitted: true, run: { _ in false }, readOnce: { true })
    f.press(.disconnectDevice)
    #expect(f.closed.isEmpty && f.notices.last == tr("Another Bluetooth change is in progress."))
}

@Test(.timeLimit(.minutes(1))) @MainActor
func lostNativeCompletionUnblocksActionsAndLateRepliesCannotConfirmRetry() async throws {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(40)
    let a = audio("A", "Speaker")
    f.devices = [a]; f.choose(a, .connectDevice)
    try await f.pressUntilFeedback(.connectDevice)
    try #require(f.menu.requests.pending == nil && f.notices == [tr("Could not connect to %@.", "Speaker")])
    f.press(.connectDevice)
    try #require(f.opens.count == 2)
    f.opens[0].onResult?(true) // late completion without a live link
    #expect(f.menu.requests.pending?.id == a.id && f.notices.count == 1)
    f.devices = [audio("A", "Speaker", connected: true)]
    f.opens[1].onResult?(true)
    #expect(f.menu.requests.pending == nil && f.notices.last == tr("Connected to %@.", "Speaker"))
    #expect(f.opened == ["A","A"])
}

@Test(.timeLimit(.minutes(1))) @MainActor
func deadlineRecognizesConfirmedLinkWithoutOpeningTwice() async throws {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(10)
    let a = audio("A", "Buds")
    f.devices = [a]; f.choose(a, .connectDevice)
    try await f.pressUntilFeedback(.connectDevice) {
        f.devices = [audio("A", "Buds", connected: true)]
    }
    #expect(f.notices == [tr("Connected to %@.", "Buds")] && f.opened == ["A"])
}

@Test @MainActor func toggleAddsItsOwnStableOptInKeyAndPreservesOldConfigurations() {
    let f = AudioFixture(); defer { f.clean() }
    #expect(ShortcutAction.allCases.map(\.rawValue) == [1, 2, 3, 4, 5, 6, 7])
    #expect(ShortcutAction.allCases.map(\.defaultsKey) == [
        "globalNoiseModeShortcut", "globalBluetoothOnShortcut", "globalBluetoothOffShortcut",
        "globalBluetoothToggleShortcut", "globalConnectDeviceShortcut", "globalDisconnectDeviceShortcut",
        "globalToggleDeviceShortcut",
    ])
    let connect = audio("A"), disconnect = audio("B"), toggle = audio("C")
    f.choose(connect, .connectDevice); f.choose(disconnect, .disconnectDevice)
    f.keys.record(.connectDevice, f.keys.event("j", code: UInt16(kVK_ANSI_J)))
    f.keys.record(.disconnectDevice, f.keys.event("k", code: UInt16(kVK_ANSI_K)))
    f.keys.shortcuts.stop(); f.keys.shortcuts.start(powerAvailable: false)
    #expect(f.keys.shortcuts.key(for: .toggleDevice) == nil)
    #expect(DeviceShortcutTargets(defaults: f.keys.defaults)[.toggleDevice] == nil)
    let preservedKeys = [ShortcutAction.connectDevice, .disconnectDevice].map {
        f.keys.defaults.data(forKey: $0.defaultsKey)
    }
    f.choose(toggle, .toggleDevice)
    #expect(f.keys.registrar.registered[.toggleDevice] == nil)
    f.keys.record(.toggleDevice, f.keys.event("j", code: UInt16(kVK_ANSI_J)))
    #expect(f.keys.shortcuts.issues[.toggleDevice] == .duplicate(.connectDevice))
    f.keys.record(.toggleDevice, f.keys.event("k", code: UInt16(kVK_ANSI_K)))
    #expect(f.keys.shortcuts.issues[.toggleDevice] == .duplicate(.disconnectDevice))
    f.keys.record(.toggleDevice, f.keys.event("u", code: UInt16(kVK_ANSI_U)))
    f.keys.shortcuts.stop(); f.keys.shortcuts.start(powerAvailable: false)
    #expect(f.keys.registrar.registered[.toggleDevice]?.keyCode == UInt32(kVK_ANSI_U))
    #expect([ShortcutAction.connectDevice, .disconnectDevice].map {
        f.keys.defaults.data(forKey: $0.defaultsKey)
    } == preservedKeys)
    let restored = DeviceShortcutTargets(defaults: f.keys.defaults)
    #expect(restored[.connectDevice]?.id == connect.id)
    #expect(restored[.disconnectDevice]?.id == disconnect.id)
    #expect(restored[.toggleDevice]?.id == toggle.id)
    f.choose(nil, .toggleDevice); f.keys.shortcuts.clear(.toggleDevice)
    #expect(DeviceShortcutTargets(defaults: f.keys.defaults)[.toggleDevice] == nil)
    #expect(Set(f.keys.registrar.registered.keys) == [.connectDevice, .disconnectDevice])
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func toggleHotkeyUsesActualPairedSnapshotAndSelectedIdentityForEachDirection() throws {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A", "Headphones", connected: true)
    let other = audio("B", "Headphones", connected: true) // matching display name isn't identity
    f.devices = [a, other]
    f.menu.refreshPairedDevices() // cache still says A is connected
    f.choose(a, .toggleDevice)
    f.keys.record(.toggleDevice, f.keys.event("u", code: UInt16(kVK_ANSI_U)))
    f.keys.shortcuts.releaseRecordingKey(f.keys.event("u", code: UInt16(kVK_ANSI_U), type: .keyUp))
    f.keys.shortcuts.onPress = { [weak f] action in f?.press(action) }

    func tap() {
        f.keys.registrar.events?(.toggleDevice, true)
        f.keys.registrar.events?(.toggleDevice, true) // held key won't alternate
        f.keys.registrar.events?(.toggleDevice, false)
    }
    f.devices = [audio(a.id, "Renamed"), other]
    let checks = f.inventoryReads
    tap()
    #expect(f.inventoryReads == checks + 1)
    #expect(f.opened == ["A"] && f.closed.isEmpty && f.notices.isEmpty)
    #expect(f.menu.requests.pending == .init(id: "A", connect: true))
    f.devices = [audio(a.id, "Renamed", connected: true), other]
    f.instant += .seconds(5) // the guard must start on completion, not the initial keypress
    for _ in 0..<8 { tap() }
    #expect(f.inventoryReads == checks + 1 && f.reads == 1)
    #expect(f.closed.isEmpty && f.opened == ["A"] && f.events == [.connecting])
    let first = try #require(f.opens.first)
    first.onResult?(true)
    let connected = tr("Connected to %@.", "Renamed")
    tap()
    f.instant += .milliseconds(999)
    tap()
    #expect(f.events == [.connecting, .finishedConnecting(connected)])
    #expect(f.closed.isEmpty && f.paused.isEmpty)

    f.devices = [audio(a.id, "Renamed"), other] // externally disconnected before the next press
    tap()
    #expect(f.opened == ["A", "A"] && f.closed.isEmpty)
    let second = try #require(f.opens.last)
    f.devices = [audio(a.id, "Renamed", connected: true), other]
    second.onResult?(true)
    f.instant += .milliseconds(999)
    tap()
    #expect(f.closed.isEmpty && f.paused.isEmpty)
    f.instant += .milliseconds(1)
    tap() // exact deadline; ignored presses must not extend protection
    #expect(f.closed == ["A"] && f.paused == ["A"] && f.allowed == ["A", "A"])
    #expect(f.notices.last == tr("Disconnected from %@.", "Renamed"))
}

@Test @MainActor func toggleGraceNeverBlocksAnotherDeviceMenuOrExplicitDisconnect() throws {
    for mode in ["other", "menu", "disconnect", "observedDrop"] {
        let f = AudioFixture(); defer { f.clean() }
        let a = audio("A"), b = audio("B", connected: true)
        f.devices = [a, b]
        f.choose(a, .toggleDevice)
        f.press(.toggleDevice)
        f.devices = [audio("A", connected: true), b]
        let receiver = try #require(f.opens.first)
        receiver.onResult?(true)
        switch mode {
        case "other":
            f.choose(b, .toggleDevice)
            f.press(.toggleDevice)
            #expect(f.closed == ["B"])
            f.choose(a, .toggleDevice)
            f.press(.toggleDevice)
            #expect(f.closed == ["B"])
        case "menu":
            f.menu.power = { true }
            f.menu.panelDidOpen()
            f.menu.toggleMenuDevice(id: a.id)
            #expect(f.closed == ["A"])
        case "disconnect":
            f.choose(a, .disconnectDevice)
            f.press(.disconnectDevice)
            #expect(f.closed == ["A"])
            f.press(.toggleDevice) // a later connection is no longer protected
            #expect(f.closed == ["A", "A"])
        default:
            f.devices = [a, b]
            f.menu.refreshPairedDevices()
            f.devices = [audio("A", connected: true), b]
            f.press(.toggleDevice)
            #expect(f.closed == ["A"])
        }
    }
}

@Test @MainActor func toggleRefusalsCallbacksAndImmediateRetryHaveBalancedFeedback() throws {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A")
    let failed = DeviceShortcutFeedback.finishedConnecting(tr("Could not connect to %@.", a.name))
    f.devices = [a]; f.choose(a, .toggleDevice)
    f.openResult = kIOReturnError
    f.press(.toggleDevice)
    #expect(f.events == [failed])
    f.openResult = kIOReturnSuccess
    f.press(.toggleDevice)
    let receiver = try #require(f.opens.last)
    receiver.onResult?(false)
    #expect(f.events == [failed, .connecting, failed])
    f.immediateReply = true
    f.press(.toggleDevice)
    #expect(f.menu.requests.pending == nil && f.opened.count == 3)
    #expect(f.events == [failed, .connecting, failed, .finishedConnecting(tr("Connected to %@.", a.name))])
}

@Test(.timeLimit(.minutes(1))) @MainActor
func toggleDeadlineAllowsRetryButProtectsConfirmedLinkFromAccidentalClose() async throws {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(20)
    let a = audio("A")
    f.devices = [a]; f.choose(a, .toggleDevice)
    try await f.pressUntilFeedback(.toggleDevice)
    try await f.pressUntilFeedback(.toggleDevice) { f.devices = [audio("A", connected: true)] }
    f.press(.toggleDevice)
    #expect(f.events == [.connecting, .finishedConnecting(tr("Could not connect to %@.", a.name)),
                         .connecting, .finishedConnecting(tr("Connected to %@.", a.name))])
    #expect(f.opened.count == 2 && f.closed.isEmpty && f.menu.requests.pending == nil)
}

@Test(requiresPanelRendering) @MainActor
func toggleHUDUsesOneNonactivatingPanelAndRespectsReduceMotion() throws {
    for reduced in [false, true] {
        let f = AudioFixture(); defer { f.clean() }
        var panels = [NSPanel]()
        let hud = ShortcutFeedbackPanel(reduceMotion: { reduced }, present: { panels.append($0) })
        let a = audio("A")
        f.devices = [a]; f.choose(a, .toggleDevice)
        func tap() { f.menu.performDeviceShortcut(.toggleDevice, feedback: hud.show) }
        tap()
        let panel = try #require(panels.first)
        let views = try #require(panel.contentView?.subviews)
        let label = try #require(views.compactMap { $0 as? NSTextField }.first)
        let spinner = try #require(views.compactMap { $0 as? NSProgressIndicator }.first)
        #expect(panel.styleMask.contains(.nonactivatingPanel) && panel.ignoresMouseEvents)
        #expect(label.stringValue == tr(reduced ? "Connecting..." : "Connecting"))
        #expect(spinner.isHidden == reduced)
        if !reduced {
            #expect(spinner.style == .spinning && spinner.isIndeterminate)
            #expect(spinner.frame.width > 0 && spinner.frame.maxX < label.frame.minX)
            #expect(panel.contentView?.bounds.contains(spinner.frame) == true)
        }
        tap()
        f.choose(nil, .toggleDevice)
        tap()
        hud.show("Unrelated notification")
        #expect(panels.count == 1 && spinner.isHidden == reduced)
        let receiver = try #require(f.opens.first)
        receiver.onResult?(!reduced)
        #expect(panels.count == 2 && panels.last === panel && spinner.isHidden)
        #expect(label.stringValue == tr(reduced ? "Could not connect to %@." : "Connected to %@.", a.name))
        hud.show("Next")
        #expect(label.stringValue == "Next")
    }
}

@Test @MainActor func toggleNeverEnablesRadioOrActsOnUnpairedUnsupportedOrUnselectedDevices() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A", connected: true)
    f.devices = [a]
    f.choose(a, .connectDevice); f.choose(a, .disconnectDevice) // still no toggle target
    f.press(.toggleDevice)
    #expect(f.reads == 0 && f.inventoryReads == 0)
    #expect(f.notices.last == tr("Choose an audio device in Keyboard shortcuts."))
    f.choose(a, .toggleDevice)
    f.authPower = false; f.press(.toggleDevice)
    #expect(f.notices.last == tr("Bluetooth is off"))
    f.authPower = nil; f.press(.toggleDevice)
    #expect(f.notices.last == tr("Bluetooth status unavailable") && f.inventoryReads == 0)
    f.authPower = true
    f.devices = [audio("B", connected: true)]; f.press(.toggleDevice)
    #expect(f.notices.last == tr("The selected audio device is no longer available."))
    f.devices = [audio(a.id, connected: true, supported: false)]; f.press(.toggleDevice)
    #expect(f.notices.last == tr("The selected audio device is no longer available."))
    #expect(f.opened.isEmpty && f.closed.isEmpty && f.paused.isEmpty && f.allowed.isEmpty)
}

@Test @MainActor func toggleSharesPowerAndMenuLocks() throws {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A", connected: true), other = audio("B")
    f.devices = [a,other]
    f.choose(a, .toggleDevice)
    f.menu.power = { true }
    f.menu.panelDidOpen()
    f.menu.toggleMenuDevice(id: other.id)
    f.press(.toggleDevice)
    #expect(f.closed.isEmpty && f.notices.last == tr("Another Bluetooth change is in progress."))
    let open = try #require(f.opens.first)
    open.onResult?(false)
    f.menu.powerControl.request(false, current: true, permitted: true, run: { _ in false }, readOnce: { true })
    f.press(.toggleDevice)
    #expect(f.closed.isEmpty && f.notices.last == tr("Another Bluetooth change is in progress."))
}

@Test @MainActor func toggleRestoresAutomaticReconnectWhenCloseFails() {
    let f = AudioFixture(); defer { f.clean() }
    let a = audio("A", connected: true)
    f.devices = [a]
    f.choose(a, .toggleDevice)
    f.closeResult = kIOReturnError
    f.press(.toggleDevice)
    #expect(f.closed == ["A"] && f.paused == ["A"] && f.allowed == ["A"])
    #expect(f.notices.last == tr("Could not disconnect %@.", a.name))
    #expect(f.menu.requests.pending == nil)
}

@Test(.timeLimit(.minutes(1))) @MainActor
func toggleKeepsSharedTimeoutAndDoesNotAutomaticallyRetry() async throws {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(20)
    let a = audio("A")
    f.devices = [a]; f.choose(a, .toggleDevice)
    try await f.pressUntilFeedback(.toggleDevice)
    #expect(f.menu.requests.pending == nil && f.opened == ["A"])
    #expect(f.events == [.connecting, .finishedConnecting(tr("Could not connect to %@.", a.name))])
    f.devices = [audio(a.id, connected: true)]
    f.press(.toggleDevice)
    #expect(f.closed == ["A"] && f.opened == ["A"])
}

@Test(requiresPanelRendering) @MainActor func deviceShortcutEditorFitsPanelForEmptyPairedAndUnavailableTargets() throws {
    let f = AudioFixture(); defer { f.clean() }
    let localizer = Localizer.shared, old = localizer.choice; defer { localizer.choice = old }
    let output = ProcessInfo.processInfo.environment["REDMI_BUDS_SHORTCUT_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    let target = audio("A", "Studio wireless headphones with an unusually descriptive Bluetooth name")
    for language in [Localizer.Choice.english,.turkish,.spanish] {
        localizer.choice = language
        for mode in ["empty","paired","unavailable"] {
            f.devices = mode == "paired" ? [target] : []
            f.choose(mode == "empty" ? nil : target, .connectDevice)
            f.menu.refreshPairedDevices()
            for open in [false,true] {
                let body = DeviceShortcutsCard(menu: f.menu, shortcuts: f.keys.shortcuts, initiallyExpanded: open)
                    .padding(14).frame(width: Theme.panelWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Color(white: 0.97)).environment(\.colorScheme, .light)
                    .environment(\.locale, localizer.locale)
                let image = try #require(ImageRenderer(content: body).cgImage)
                #expect(image.width == Int(Theme.panelWidth))
                #expect((45..<330).contains(image.height))
                if open, let output {
                    let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try data.write(to: output.appendingPathComponent("devices-\(language.rawValue)-\(mode).png"))
                }
            }
        }
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func menuRowToggleUsesFreshIdentityAndDirectionRatherThanRenderedState() throws {
    let f = AudioFixture(); defer { f.clean() }
    let paired = audio("A"), linked = audio("A", connected: true), peer = audio("B")
    f.devices = [paired, peer]
    f.menu.power = { true }
    f.menu.panelDidOpen()
    f.devices = [linked, peer] // external link change while the screen still shows paired
    f.menu.toggleMenuDevice(id: paired.id)
    #expect(f.closed == ["A"] && f.paused == ["A"] && f.reads == 1)
    f.devices = [paired, peer]
    f.menu.toggleMenuDevice(id: linked.id)
    #expect(f.opened == ["A"] && f.allowed == ["A"] && f.reads == 2)
    #expect(!f.menu.canToggleMenuDevice(id: peer.id))
    f.menu.toggleMenuDevice(id: peer.id)
    #expect(f.opened == ["A"] && f.reads == 2)
    let first = try #require(f.opens.first)
    first.onResult?(false)
    #expect(f.menu.requests.failure == paired.name)
    f.menu.panelDidClose()
    f.menu.panelDidOpen()
    f.menu.toggleMenuDevice(id: paired.id)
    #expect(f.menu.requests.failure == nil && f.opened == ["A", "A"])
    f.opens.last?.onResult?(true)
}

@Test @MainActor func menuRowsRejectStaleDuplicateMissingAndUnsupportedDevices() {
    let f = AudioFixture(); defer { f.clean() }
    let paired = audio("A"), keyboard = audio("A", supported: false)
    f.menu.power = { true }
    for replacement in [[audio("B")], [keyboard], [paired, paired], [paired, audio("A", connected: true)], []] {
        f.devices = [paired]
        f.menu.panelDidOpen()
        #expect(f.menu.canToggleMenuDevice(id: "A"))
        f.devices = replacement
        f.menu.toggleMenuDevice(id: "A")
        #expect(!f.menu.canToggleMenuDevice(id: "A"))
        f.menu.panelDidClose()
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty && f.paused.isEmpty && f.allowed.isEmpty)
}

@Test @MainActor func menuRowsStayInertWhenHiddenOrPowerChanges() {
    let f = AudioFixture(); defer { f.clean() }
    f.devices = [audio("A"), audio("K", supported: false)]
    for state: Bool? in [false, nil] {
        f.menu.power = { state }
        f.menu.panelDidOpen()
        f.menu.toggleMenuDevice(id: "A")
        f.menu.panelDidClose()
    }
    #expect(f.reads == 0)
    f.menu.power = { true }
    for state: Bool? in [false, nil] {
        f.menu.panelDidOpen()
        f.authPower = state
        f.menu.toggleMenuDevice(id: "K")
        f.menu.toggleMenuDevice(id: "A")
        #expect(!f.menu.canToggleMenuDevice(id: "A"))
        f.menu.panelDidClose()
        f.authPower = true
        f.menu.toggleMenuDevice(id: "A")
    }
    #expect(f.reads == 2 && f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func menuOpeningDoesNotScheduleReadsOrTryToConnect() async throws {
    let f = AudioFixture(); defer { f.clean() }
    f.devices = [audio("A"), audio("B", connected: true)]
    f.menu.power = { true }
    for _ in 0..<30 { f.menu.panelDidOpen() }
    for _ in 0..<30 { _ = f.menu.canToggleMenuDevice(id: "A") }
    // Cross the former 350 ms probe deadline.
    try await Task.sleep(for: .milliseconds(600))
    #expect(f.inventoryReads == 1 && f.reads == 0)
    f.menu.panelDidClose()
    f.menu.updatePower()
    #expect(f.inventoryReads == 1 && f.opened.isEmpty && f.closed.isEmpty)
}

/// Exercise the real SwiftUI row with window-local events only. No Bluetooth
/// framework calls, system-wide events, or visible windows.
@Test(requiresPanelRendering) @MainActor func bluetoothRowRespondsAtIconNameAndTrailingWhitespace() async throws {
    _ = NSApplication.shared
    let f = AudioFixture(); defer { f.clean() }
    f.menu.power = { true }
    let name = "Redmi Buds 6 Lite"
    f.devices = [audio("A", name)]
    let model = BudsViewModel(monitorConnections: false, noiseShortcutPreferences: .init(defaults: f.keys.defaults),
                              writeFrame: { _ in Issue.record("Unexpected device command"); return false })
    let width = Theme.panelWidth, height: CGFloat = 265
    let view = BluetoothPanelView(controller: f.menu, model: model, onHeight: { _ in })
        .frame(width: width, height: height, alignment: .topLeading)
        .defaultAppStorage(f.keys.defaults)
    let host = NSHostingView(rootView: view)
    let panel = NSPanel(contentRect: .init(x: 0, y: 0, width: width, height: height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.animationBehavior = .none
    panel.setFrameOrigin(NSPoint(x: -4000, y: -4000))
    panel.alphaValue = 0
    f.menu.panelDidOpen()
    panel.orderFront(nil)
    defer { f.menu.panelDidClose(); panel.orderOut(nil) }

    func click(x: CGFloat, expectedRequests: Int) async throws {
        host.layoutSubtreeIfNeeded()
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: kind, // The unsectioned first row sits directly below the power header.
                location: .init(x: x, y: height - 66),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
        let deadline = ContinuousClock.now + .seconds(1)
        while f.opened.count + f.closed.count < expectedRequests && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(f.opened.count + f.closed.count == expectedRequests)
    }

    try await click(x: 38, expectedRequests: 1)
    let first = try #require(f.opens.first)
    f.devices = [audio("A", name, connected: true)]
    first.onResult?(true)
    try await Task.sleep(for: .milliseconds(40))
    try await click(x: 98, expectedRequests: 2)
    #expect(f.closed == ["A"])
    f.devices = [audio("A", name)]
    f.menu.update()
    try await Task.sleep(for: .milliseconds(40))
    try await click(x: width - 26, expectedRequests: 3)
    #expect(f.opened == ["A", "A"] && f.reads == 3)
    f.opens.last?.onResult?(true)
}
