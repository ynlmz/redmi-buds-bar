import AppKit
import Observation
import SwiftUI

/// Borderless floating panel that can take key focus (menus, Escape) without activating the app.
private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: BudsViewModel!
    private var statusItem: NSStatusItem!
    private var panel: PopupPanel?
    private var panelContentHeight: CGFloat = 200
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private let noiseShortcut = NoiseModeShortcut()
    private let shortcutFeedback = ShortcutFeedbackPanel()
    private var appliedStatusIconVisibility: Bool?
    private var resizeScheduled = false
    private var externalAnchor: NSRect?
    private var launchPanelURL: URL?
    static let showStatusIconKey = "showRedmiBudsBarIcon"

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
        noiseShortcut.onPress = { [weak self] in self?.model.toggleNoiseModeFromShortcut() }
        noiseShortcut.start()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: "REDMI Buds")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: .leftMouseUp)
        }
        updateStatusItem()
        observeModel()
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Changing NSStatusItem visibility can itself post a defaults notification.
            Task { @MainActor in self?.updateStatusItem() }
        }
        LaunchAtLogin.applyDefaultOnFirstRun()
        if let url = launchPanelURL {
            launchPanelURL = nil
            handlePanelURL(url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        noiseShortcut.stop()
    }

    // MARK: Status item

    /// Re-arms an observation of everything the status item shows, so it updates live.
    private func observeModel() {
        withObservationTracking {
            _ = lowestBattery
            _ = model.connection
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateStatusItem()
                self?.observeModel()
            }
        }
    }

    private var lowestBattery: Int? {
        let battery = model.state.battery
        let left = battery.left?.percent
        let right = battery.right?.percent
        if let left, let right { return min(left, right) }
        return left ?? right
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if panel?.isVisible != true { openPanel() }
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
        let showIcon = UserDefaults.standard.object(forKey: Self.showStatusIconKey) as? Bool ?? true
        if appliedStatusIconVisibility != showIcon {
            appliedStatusIconVisibility = showIcon
            if statusItem.isVisible != showIcon {
                statusItem.isVisible = showIcon
                schedulePanelResize()
            }
        }
        guard let button = statusItem?.button else { return }
        let showBattery = UserDefaults.standard.object(forKey: "showBatteryInMenuBar") as? Bool ?? true
        let title = if showBattery, model.connection == .connected, let percent = lowestBattery {
            " \(percent)%"
        } else {
            ""
        }
        if button.title != title {
            button.title = title
            schedulePanelResize()
        }
    }

    // MARK: Panel

    @objc private func togglePanel() {
        if panel?.isVisible == true { closePanel() } else { openPanel() }
    }

    private var statusButtonAnchor: (frame: NSRect, screen: NSScreen?)? {
        guard statusItem.isVisible, let button = statusItem.button, let window = button.window else { return nil }
        return (window.convertToScreen(button.convert(button.bounds, to: nil)), window.screen)
    }

    private var panelAnchor: (frame: NSRect, screen: NSScreen?)? {
        if let frame = externalAnchor, let screen = screen(containing: frame) { return (frame, screen) }
        if let anchor = statusButtonAnchor { return anchor }
        // Finder can still reopen Settings when the app's own icon is hidden.
        guard let screen = NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        return (NSRect(x: frame.midX, y: frame.maxY, width: 0, height: 0), screen)
    }

    private func makePanel() -> PopupPanel {
        let hosting = NSHostingView(rootView: PanelView(model: model, noiseShortcut: noiseShortcut) { [weak self] height in
            guard let self, self.panelContentHeight != height else { return }
            self.panelContentHeight = height
            self.schedulePanelResize()
        })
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
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = background
        return panel
    }

    private func openPanel() {
        guard panelAnchor != nil else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        syncPanelSize()
        panel.orderFrontRegardless()
        panel.makeKey()
        // No window-frame animation: the panel remains anchored even if state updates on open.
        installMonitors()
    }

    private func closePanel() {
        guard let panel, panel.isVisible else { return }
        noiseShortcut.cancelRecording()
        removeMonitors()
        panel.orderOut(nil)
        externalAnchor = nil
    }

    private func schedulePanelResize() {
        guard !resizeScheduled, panel?.isVisible == true else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeScheduled = false
            if self.panel?.isVisible == true { self.syncPanelSize() }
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
        let maxHeight = max(1, min(Theme.maxPanelHeight, top - visible.minY - Self.screenMargin))
        let height = min(max(panelContentHeight, 80), maxHeight)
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
                if event.type == .leftMouseDown,
                   (self.statusButtonAnchor?.frame.contains(point) == true
                    || (!event.modifierFlags.contains(.option) && self.externalAnchor?.contains(point) == true)) {
                    return
                }
                self.closePanel()
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                if event.type == .keyUp {
                    self.noiseShortcut.releaseRecordingKey(event)
                    return false
                }
                if self.noiseShortcut.capture(event) { return true }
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
