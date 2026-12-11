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
    var devices: [BluetoothMenuDevice] = []
    var authPower: Bool? = true, reads = 0
    var opened: [String] = [], closed: [String] = [], allowed: [String] = [], paused: [String] = []
    var notices: [String] = [], opens: [ConnectionReceiver] = []
    var openResult = kIOReturnSuccess, closeResult = kIOReturnSuccess

    lazy var menu: BluetoothDeviceMenu = {
        let controller = BluetoothDeviceMenu(powerOptIn: { false }, hasPowerHelper: { false },
            runPower: { _ in Issue.record("Device shortcut must never change power"); return false },
            defaults: keys.defaults, connectionTimeout: timeout, pairedEndpoints: { [unowned self] in
                devices.map { row in PairedAudioEndpoint(row: row, open: { [unowned self] receiver in
                    opened.append(row.id); opens.append(receiver); return openResult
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
    func press(_ action: ShortcutAction) { menu.performDeviceShortcut(action) { [weak self] in self?.notices.append($0) } }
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
    f.menu.changeConnection(.init(id: a.id, connect: true))
    f.press(.disconnectDevice)
    #expect(f.opened == ["A"] && f.closed.isEmpty && f.reads == 0)
    #expect(f.notices.last == tr("Another Bluetooth change is in progress."))
    f.opens[0].onResult?(false)
    f.press(.connectDevice)
    f.menu.changeConnection(.init(id: b.id, connect: false))
    #expect(f.opened == ["A","A"] && f.closed.isEmpty)
    f.opens[1].onResult?(false)
    f.menu.powerControl.request(false, current: true, permitted: true, run: { _ in false }, readOnce: { true })
    f.press(.disconnectDevice)
    #expect(f.closed.isEmpty && f.notices.last == tr("Another Bluetooth change is in progress."))
}

@Test @MainActor func lostNativeCompletionUnblocksActionsAndLateRepliesCannotConfirmRetry() async {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(40)
    let a = audio("A", "Speaker")
    f.devices = [a]; f.choose(a, .connectDevice); f.press(.connectDevice)
    let max = ContinuousClock.now + .seconds(2)
    while f.menu.requests.pending != nil && ContinuousClock.now < max { try? await Task.sleep(for: .milliseconds(3)) }
    #expect(f.menu.requests.pending == nil && f.notices == [tr("Could not connect to %@.", "Speaker")])
    f.press(.connectDevice)
    f.opens[0].onResult?(true) // late completion without a live link
    #expect(f.menu.requests.pending?.id == a.id && f.notices.count == 1)
    f.devices = [audio("A", "Speaker", connected: true)]
    f.opens[1].onResult?(true)
    #expect(f.menu.requests.pending == nil && f.notices.last == tr("Connected to %@.", "Speaker"))
    #expect(f.opened == ["A","A"])
}

@Test @MainActor func deadlineRecognizesConfirmedLinkWithoutOpeningTwice() async {
    let f = AudioFixture(); defer { f.clean() }
    f.timeout = .milliseconds(10)
    let a = audio("A", "Buds")
    f.devices = [a]; f.choose(a, .connectDevice); f.press(.connectDevice)
    f.devices = [audio("A", "Buds", connected: true)]
    let max = ContinuousClock.now + .seconds(2)
    while f.menu.requests.pending != nil && ContinuousClock.now < max { try? await Task.sleep(for: .milliseconds(3)) }
    #expect(f.notices == [tr("Connected to %@.", "Buds")] && f.opened == ["A"])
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
