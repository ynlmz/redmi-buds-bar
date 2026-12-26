import AppKit
import BudsProtocol
import Observation
import SwiftUI

/// Composition root: creates the long-lived objects and connects them. Behavior lives in those objects.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: BudsViewModel!
    private var statusItem: StatusItemController!
    private var panel: PanelController!
    private let shortcuts = GlobalShortcuts(registrar: CarbonShortcutRegistrar())
    private let shortcutFeedback = ShortcutFeedbackPanel()
    private let services = AppServices.current
    private var bluetoothStatus: NativeBluetoothStatus { services.bluetoothStatus }
    private var bluetoothMenu: BluetoothDeviceMenu { services.bluetoothMenu }
    private let bluetoothAppearance = BluetoothIconAppearanceStore()
    private let navigation = PanelNavigation()
    private let equalizer = EqualizerWorkspace()
    private var launchPanelURL: URL?

    // MARK: Application lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Menu bar only, also when launched outside an app bundle (LSUIElement covers the bundled case).
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = services.makeModel()
        model.shortcutFeedback = { [weak self] in self?.shortcutFeedback.show($0) }
        model.controlSessionDidEnd = { [weak self] in
            guard let self, self.equalizer.discardLiveDraft() else { return }
            self.navigation.editorDidClose()
        }
        statusItem = makeStatusItem()
        panel = makePanel()
        connectBluetooth()
        connectShortcuts()
        bluetoothAppearance.onColorPreviewChange = { [weak self] in self?.updateStatusItem() }
        updateStatusItem()
        observeModel()
        observePreferences()
        services.didLaunch { [weak self] in self?.panel.open() }
        if let url = launchPanelURL {
            launchPanelURL = nil
            handlePanelURL(url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        bluetoothMenu.panelDidClose()
        shortcuts.stop()
        bluetoothStatus.stop()
        model?.stopBackgroundReconnects()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isShowing(.buds) { panel.open() }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.last else { return }
        if model == nil {
            launchPanelURL = url
        } else {
            handlePanelURL(url)
        }
    }

    private func handlePanelURL(_ url: URL) {
        if let request = PanelRequest(url: url) { panel.toggle(request) }
    }

    // MARK: Wiring

    private func makeStatusItem() -> StatusItemController {
        let item = StatusItemController(appearance: bluetoothAppearance)
        item.onClick = { [weak self] in self?.statusItemClicked($0) }
        item.onWidthChange = { [weak self] in self?.panel?.scheduleResize() }
        return item
    }

    private func makePanel() -> PanelController {
        PanelController(delegate: .init(
            statusItemAnchor: { [weak self] in self?.statusItem.anchor },
            makeContent: { [unowned self] mode, onHeight in
                switch mode {
                case .buds:
                    AnyView(PanelView(
                        content: PanelContent(model: model, navigation: navigation, equalizer: equalizer,
                                              shortcuts: shortcuts, deviceMenu: bluetoothMenu,
                                              bluetoothAppearance: bluetoothAppearance),
                        onContentHeightChange: onHeight))
                case .bluetooth:
                    AnyView(BluetoothPanelView(controller: bluetoothMenu, model: model, onHeight: onHeight))
                }
            },
            willOpen: { [weak self] mode in
                guard let self else { return }
                self.shortcuts.setPowerAvailable(self.bluetoothMenu.powerShortcutsAvailable)
                if mode == .bluetooth { self.bluetoothMenu.panelDidOpen() }
            },
            didClose: { [weak self] mode in
                self?.shortcuts.cancelRecording()
                self?.bluetoothAppearance.cancelColorPreview()
                self?.navigation.panelDidClose()
                if mode == .bluetooth { self?.bluetoothMenu.panelDidClose() }
            },
            handleKey: { [weak self] event in
                if event.type == .keyUp { self?.shortcuts.releaseRecordingKey(event); return false }
                return self?.shortcuts.capture(event) == true
            }))
    }

    private func connectBluetooth() {
        bluetoothMenu.power = { [weak self] in self?.bluetoothStatus.snapshot.powerOn }
        bluetoothMenu.readPowerOnce = { [weak self] in self?.bluetoothStatus.confirmManualPowerOnce() }
        bluetoothMenu.refresh = { [weak self] in self?.bluetoothStatus.refresh() }
        bluetoothMenu.beforeDisconnect = { [weak self] id in self?.model.pauseAutomaticReconnect(id: id) }
        bluetoothMenu.allowConnection = { [weak self] id in self?.model.resumeAutomaticReconnect(id: id) }
        bluetoothMenu.openBuds = { [weak self] in
            DispatchQueue.main.async { self?.panel.open() }
        }
        bluetoothStatus.didChange = { [weak self] in
            guard let self else { return }
            self.updateStatusItem()
            self.bluetoothMenu.updatePower()
            if self.panel.isShowing(.bluetooth) { self.bluetoothMenu.update() }
        }
    }

    private func connectShortcuts() {
        shortcuts.onPress = { [weak self] action in
            guard let self, self.model.sessionActive else { return }
            if action == .noiseMode {
                self.model.toggleNoiseModeFromShortcut()
            } else if action.connectionIntent != nil {
                self.bluetoothMenu.performDeviceShortcut(action) { [weak self] in self?.shortcutFeedback.show($0) }
            } else {
                self.bluetoothMenu.performPowerShortcut(action) { [weak self] in self?.shortcutFeedback.show($0) }
            }
        }
        shortcuts.start(powerAvailable: bluetoothMenu.powerShortcutsAvailable)
    }

    // MARK: Status item

    private func statusItemClicked(_ click: StatusItemController.Click) {
        guard MenuBarIconStyle.current == .bluetooth else { panel.toggle(); return }
        bluetoothStatus.refresh()
        let snapshot = bluetoothStatus.snapshot
        let opensBuds = click != .secondary && snapshot.status.opensBudsPanel(
            optionHeld: click == .option, hasConnectedBuds: snapshot.hasConnectedBuds)
        panel.toggle(opensBuds ? .buds : .bluetooth)
    }

    private func updateStatusItem() {
        let style = MenuBarIconStyle.current
        if model.sessionActive && style == .bluetooth { bluetoothStatus.start() } else { bluetoothStatus.stop() }
        let battery = StatusBatteryPresentation(battery: model.state.battery, isConnected: model.connection == .connected,
                                               style: MenuBarBatteryStyle.current, locale: Localizer.shared.locale)
        statusItem.update(battery: battery, iconStyle: style, bluetooth: bluetoothStatus.snapshot)
    }

    /// Re-arms an observation of everything the status item shows, so it updates live.
    private func observeModel() {
        withObservationTracking {
            _ = model.sessionActive
            _ = model.state.battery
            _ = model.connection
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateStatusItem()
                self?.observeModel()
            }
        }
    }

    private func observePreferences() {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Changing NSStatusItem visibility can itself post a defaults notification.
            Task { @MainActor in
                guard let self else { return }
                self.shortcuts.setPowerAvailable(self.bluetoothMenu.powerShortcutsAvailable)
                self.updateStatusItem()
            }
        }
    }
}
