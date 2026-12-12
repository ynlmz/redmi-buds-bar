import AppKit
import BudsProtocol
import Observation
import SwiftUI

/// Borderless floating panel that can take key focus (menus, Escape) without activating the app.
private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var model: BudsViewModel!
    private var statusItem: NSStatusItem!
    private var panel: PopupPanel?
    private enum PanelMode { case buds, bluetooth }
    private var panelMode: PanelMode = .buds
    private var panelSizing = PanelSizing()
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private let shortcuts = GlobalShortcuts(registrar: CarbonShortcutRegistrar())
    private let shortcutFeedback = ShortcutFeedbackPanel()
    private let bluetoothStatus = NativeBluetoothStatus()
    private let bluetoothMenu = BluetoothDeviceMenu()
    private let bluetoothAppearance = BluetoothIconAppearanceStore()
    private var lastKnownBluetoothLook = BluetoothIconState.poweredOff
    private enum StatusArtwork: Equatable {
        case earbuds(ring: Int?)
        case bluetooth(BluetoothIconLook, BluetoothIconSize, ring: Int?)
    }
    private var renderedArtwork: StatusArtwork?
    private var externalAnchor: NSRect?
    private var launchPanelURL: URL?

    private static let gap: CGFloat = 4
    private static let screenMargin: CGFloat = 8

    /// `earbuds` exists on recent SF Symbols versions; fall back to headphones otherwise.
    private static let symbolName: String =
        NSImage(systemSymbolName: "earbuds", accessibilityDescription: nil) != nil ? "earbuds" : "headphones"

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Menu bar only, also when launched outside an app bundle (LSUIElement covers the bundled case).
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = BudsViewModel()
        model.shortcutFeedback = { [weak self] message in self?.shortcutFeedback.show(message) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // The menu bar is the app’s primary entry point; never read the old hide-icon preference.
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        bluetoothMenu.power = { [weak self] in self?.bluetoothStatus.snapshot.powerOn }
        bluetoothMenu.readPowerOnce = { [weak self] in self?.bluetoothStatus.confirmManualPowerOnce() }
        bluetoothMenu.refresh = { [weak self] in self?.bluetoothStatus.refresh() }
        bluetoothMenu.beforeDisconnect = { [weak self] id in self?.model.pauseAutomaticReconnect(id: id) }
        bluetoothMenu.allowConnection = { [weak self] id in self?.model.resumeAutomaticReconnect(id: id) }
        bluetoothMenu.openBuds = { [weak self] in
            DispatchQueue.main.async { self?.openPanel() }
        }
        bluetoothStatus.didChange = { [weak self] in
            guard let self else { return }
            self.updateStatusItem()
            // Follow system link events across panel closes only while undo is
            // possible. Hidden panels never schedule availability checks.
            if self.bluetoothMenu.availability.hasManualDisconnect ||
                (self.panelMode == .bluetooth && self.panel?.isVisible == true) {
                self.bluetoothMenu.update()
            } else {
                self.bluetoothMenu.updatePower()
            }
        }
        shortcuts.onPress = { [weak self] action in
            guard let self else { return }
            if action == .noiseMode { self.model.toggleNoiseModeFromShortcut() }
            else if action.connectionIntent != nil {
                self.bluetoothMenu.performDeviceShortcut(action) { [weak self] in self?.shortcutFeedback.show($0) }
            } else { self.bluetoothMenu.performPowerShortcut(action) { [weak self] in self?.shortcutFeedback.show($0) } }
        }
        shortcuts.start(powerAvailable: bluetoothMenu.powerShortcutsAvailable)
        bluetoothAppearance.onColorPreviewChange = { [weak self] in self?.updateStatusItem() }
        updateStatusItem()
        observeModel()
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
        LaunchAtLogin.applyDefaultOnFirstRun()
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

    // MARK: Status item

    /// Re-arms an observation of everything the status item shows, so it updates live.
    private func observeModel() {
        withObservationTracking {
            _ = model.state.battery
            _ = model.connection
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateStatusItem()
                self?.observeModel()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if panel?.isVisible != true || panelMode != .buds { openPanel() }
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
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "redmibudsbar", parts.host == "toggle-panel",
              let query = parts.queryItems, query.count == 4,
              let primary = NSScreen.screens.first else { return }
        func value(_ name: String) -> CGFloat? {
            guard let raw = query.first(where: { $0.name == name })?.value,
                  let number = Double(raw), number.isFinite else { return nil }
            return CGFloat(number)
        }
        guard let x = value("x"), let y = value("y"), let w = value("w"), let h = value("h"),
              (1...256).contains(w), (1...128).contains(h) else { return }
        // Hammerspoon measures from the top of the primary display, AppKit from its bottom.
        let frame = NSRect(x: x, y: primary.frame.maxY - y - h, width: w, height: h)
        guard screen(containing: frame) != nil else { return }
        if panel?.isVisible == true {
            closePanel()
        } else {
            externalAnchor = frame
            openPanel()
        }
    }

    private func screen(containing frame: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let style = MenuBarIconStyle.current
        if style == .bluetooth { bluetoothStatus.start() }
        else { bluetoothStatus.stop() }
        let battery = StatusBatteryPresentation(battery: model.state.battery, isConnected: model.connection == .connected,
                                               style: MenuBarBatteryStyle.current, locale: Localizer.shared.locale)
        let iconDescription = updateStatusIcon(button, style: style, ring: battery.ringPercent)
        let tooltip = battery.detail.map { iconDescription + "\n" + $0 } ?? iconDescription
        if button.toolTip != tooltip { button.toolTip = tooltip }
        let label = battery.percentage.map { tr("%@, Earbuds battery %@", iconDescription, $0) } ?? iconDescription
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }

        let title = battery.title
        if !button.attributedTitle.isEqual(to: title) {
            button.attributedTitle = title
            schedulePanelResize()
        }
    }

    private func updateStatusIcon(_ button: NSStatusBarButton, style: MenuBarIconStyle, ring: Int?) -> String {
        let artwork: StatusArtwork
        let description: String
        if style == .bluetooth {
            let snapshot = bluetoothStatus.snapshot
            if let known = BluetoothIconState(powerOn: snapshot.powerOn, hasConnectedBuds: snapshot.hasConnectedBuds) {
                lastKnownBluetoothLook = known
            }
            artwork = .bluetooth(bluetoothAppearance.displayedLook(for: lastKnownBluetoothLook),
                                 bluetoothAppearance.value.size, ring: ring)
            switch snapshot.status {
            case .off: description = tr("Bluetooth is off")
            case .on: description = tr("Bluetooth is on · No connected devices")
            case .connected: description = tr("Bluetooth is on · Devices connected")
            case .unavailable: description = tr("Bluetooth status unavailable")
            }
        } else {
            artwork = .earbuds(ring: ring)
            description = "REDMI Buds"
        }
        guard renderedArtwork != artwork else { return description }
        renderedArtwork = artwork
        let previousSize = button.image?.size
        switch artwork {
        case .earbuds(let ring):
            if let glyph = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: description), let ring {
                button.image = StatusBatteryRing.integrating(with: glyph, percent: ring)
            } else {
                button.image = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: description)
            }
        case .bluetooth(let look, let size, let ring):
            button.image = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: ring)
        }
        if button.image?.size != previousSize { schedulePanelResize() }
        return description
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        guard MenuBarIconStyle.current == .bluetooth else { togglePanel(); return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            bluetoothStatus.refresh()
            togglePanel(.bluetooth)
            return
        }
        let optionHeld = NSEvent.modifierFlags.contains(.option) ||
            (NSApp.currentEvent?.modifierFlags.contains(.option) ?? false)
        bluetoothStatus.refresh()
        let snapshot = bluetoothStatus.snapshot
        if snapshot.status.opensBudsPanel(optionHeld: optionHeld, hasConnectedBuds: snapshot.hasConnectedBuds) {
            togglePanel()
        } else {
            togglePanel(.bluetooth)
        }
    }

    // MARK: Panel

    private func togglePanel(_ mode: PanelMode = .buds) {
        if panelMode == mode, panel?.isVisible == true { closePanel() }
        else { openPanel(mode) }
    }

    private var statusButtonAnchor: (frame: NSRect, screen: NSScreen?)? {
        guard statusItem.isVisible, let button = statusItem.button, let window = button.window else { return nil }
        return (window.convertToScreen(button.convert(button.bounds, to: nil)), window.screen)
    }

    private var panelAnchor: (frame: NSRect, screen: NSScreen?)? {
        if let frame = externalAnchor, let screen = screen(containing: frame) { return (frame, screen) }
        if let anchor = statusButtonAnchor { return anchor }
        // Keep Finder reopen usable while the status item window is unavailable.
        guard let screen = NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        return (NSRect(x: frame.midX, y: frame.maxY, width: 0, height: 0), screen)
    }

    private func makePanel() -> PopupPanel {
        let mode = panelMode
        let host = panelSizing.replaceHost(initialHeight: mode == .bluetooth ? 330 : 200)
        let onHeight: (CGFloat) -> Void = { [weak self] height in
            guard let self, self.panelSizing.measure(height, from: host) else { return }
            self.schedulePanelResize()
        }
        let content: AnyView = switch mode {
        case .buds: AnyView(PanelView(model: model, shortcuts: shortcuts, deviceMenu: bluetoothMenu,
                                      bluetoothAppearance: bluetoothAppearance,
                                      onContentHeightChange: onHeight))
        case .bluetooth: AnyView(BluetoothPanelView(controller: bluetoothMenu, model: model, onHeight: onHeight))
        }
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Theme.panelCornerRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        hosting.frame = background.bounds
        background.addSubview(hosting)

        let panel = PopupPanel(
            contentRect: NSRect(x: 0, y: 0, width: Theme.panelWidth, height: 200),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        if mode == .bluetooth { panel.delegate = self }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = background
        return panel
    }

    private func openPanel(_ mode: PanelMode = .buds) {
        guard panelAnchor != nil else { return }
        shortcuts.setPowerAvailable(bluetoothMenu.powerShortcutsAvailable)
        if mode != panelMode {
            let anchor = mode == .buds ? externalAnchor : nil
            closePanel()
            externalAnchor = anchor
            panel = nil
            panelMode = mode
        }
        if mode == .bluetooth { bluetoothMenu.update() }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        syncPanelSize()
        panel.orderFrontRegardless()
        panel.makeKey()
        if mode == .bluetooth {
            updateBluetoothPanelVisibility(panel)
            // The first layout can happen while the new window is still hidden.
            // Reconcile its latest sample after ordering it on screen.
            schedulePanelResize()
        }
        // No window-frame animation: the panel remains anchored even if state updates on open.
        installMonitors()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        updateBluetoothPanelVisibility(window)
    }

    private func updateBluetoothPanelVisibility(_ window: NSWindow) {
        guard panelMode == .bluetooth else { return }
        if window.isVisible && window.occlusionState.contains(.visible) {
            bluetoothMenu.panelDidOpen()
        } else {
            bluetoothMenu.panelDidClose()
        }
    }

    private func closePanel() {
        guard let panel, panel.isVisible else { return }
        shortcuts.cancelRecording()
        bluetoothAppearance.cancelColorPreview()
        removeMonitors()
        panel.orderOut(nil)
        if panelMode == .bluetooth {
            bluetoothMenu.panelDidClose()
            self.panel = nil
        }
        externalAnchor = nil
    }

    private func schedulePanelResize() {
        guard let host = panelSizing.queueResize() else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panelSizing.beginResize(for: host), self.panel?.isVisible == true else { return }
            self.syncPanelSize()
        }
    }

    /// Resizes the panel to the SwiftUI ideal size, keeping its top edge pinned under the status item
    /// and the whole panel inside the visible frame of the status item's screen.
    private func syncPanelSize() {
        guard let panel,
              let anchor = panelAnchor,
              let screen = anchor.screen ?? NSScreen.main else { return }
        let buttonRect = anchor.frame
        let visible = screen.visibleFrame

        let width = Theme.panelWidth
        let top = min(buttonRect.minY - Self.gap, visible.maxY - Self.screenMargin)
        let maxHeight = max(1, top - visible.minY - Self.screenMargin)
        let height = panelSizing.height(clampedTo: maxHeight)
        var x = buttonRect.midX - width / 2
        x = min(max(x, visible.minX + Self.screenMargin), visible.maxX - width - Self.screenMargin)

        let frame = NSRect(x: x, y: top - height, width: width, height: height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    private func installMonitors() {
        removeMonitors()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                let point = event.window?.convertPoint(toScreen: event.locationInWindow)
                    ?? event.locationInWindow
                // The status button handles its own click on mouse-up. Closing on
                // the same click's mouse-down would immediately reopen the panel.
                if self.statusButtonAnchor?.frame.contains(point) == true
                    || (event.type == .leftMouseDown && !event.modifierFlags.contains(.option)
                        && self.externalAnchor?.contains(point) == true) {
                    return
                }
                self.closePanel()
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                if event.type == .keyUp {
                    self.shortcuts.releaseRecordingKey(event)
                    return false
                }
                if self.shortcuts.capture(event) { return true }
                guard event.keyCode == 53 else { return false }  // Escape
                self.closePanel()
                return true
            }
            return consumed ? nil : event
        }
    }

    private func removeMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        clickMonitor = nil
        keyMonitor = nil
    }
}

@main
struct RedmiBudsBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The UI lives in an AppKit status item and panel owned by `AppDelegate`; SwiftUI needs at least one scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}
