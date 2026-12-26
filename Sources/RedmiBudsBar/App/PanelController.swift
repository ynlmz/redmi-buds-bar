import AppKit
import SwiftUI

enum PanelMode { case buds, bluetooth }

/// Borderless floating panel that can take key focus (menus, Escape) without activating the app.
private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the panel window: where it is anchored, how tall it is, and when a click or key closes it.
@MainActor
final class PanelController {
    typealias Anchor = (frame: NSRect, screen: NSScreen?)

    /// Everything the window needs from the app around it.
    struct Delegate {
        var statusItemAnchor: () -> Anchor?
        var makeContent: (PanelMode, _ onHeight: @escaping (CGFloat) -> Void) -> AnyView
        var willOpen: (PanelMode) -> Void
        var didClose: (PanelMode) -> Void
        /// Offered every key event first. Returns true if the event was consumed.
        var handleKey: (NSEvent) -> Bool
    }

    private static let gap: CGFloat = 4
    private static let screenMargin: CGFloat = 8

    private let delegate: Delegate
    private var panel: PopupPanel?
    private(set) var mode = PanelMode.buds
    private var sizing = PanelSizing()
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var externalAnchor: NSRect?

    init(delegate: Delegate) { self.delegate = delegate }

    var isVisible: Bool { panel?.isVisible == true }
    func isShowing(_ mode: PanelMode) -> Bool { isVisible && self.mode == mode }

    // MARK: Opening and closing

    func toggle(_ mode: PanelMode = .buds) {
        if isShowing(mode) { close() } else { open(mode) }
    }

    func toggle(_ request: PanelRequest) {
        guard let primary = NSScreen.screens.first else { return }
        let frame = request.anchor(primaryScreenMaxY: primary.frame.maxY)
        guard Self.screen(containing: frame) != nil else { return }
        if isVisible {
            close()
        } else {
            externalAnchor = frame
            open()
        }
    }

    func open(_ mode: PanelMode = .buds) {
        guard anchor != nil else { return }
        if mode != self.mode {
            let anchor = mode == .buds ? externalAnchor : nil
            close()
            externalAnchor = anchor
            panel = nil
            self.mode = mode
        }
        delegate.willOpen(mode)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        syncSize()
        panel.orderFrontRegardless()
        panel.makeKey()
        // The first layout of the Bluetooth list can happen while the new window is still
        // hidden. Reconcile its latest sample after ordering it on screen.
        if mode == .bluetooth { scheduleResize() }
        // No window-frame animation: the panel remains anchored even if state updates on open.
        installMonitors()
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        removeMonitors()
        panel.orderOut(nil)
        if mode == .bluetooth { self.panel = nil }
        externalAnchor = nil
        delegate.didClose(mode)
    }

    // MARK: Window

    private func makePanel() -> PopupPanel {
        let host = sizing.replaceHost(initialHeight: mode == .bluetooth ? 330 : 200)
        let content = delegate.makeContent(mode) { [weak self] height in
            guard let self, self.sizing.measure(height, from: host) else { return }
            self.scheduleResize()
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
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = background
        return panel
    }

    func scheduleResize() {
        guard let host = sizing.queueResize() else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sizing.beginResize(for: host), self.isVisible else { return }
            self.syncSize()
        }
    }

    /// Resizes the panel to the SwiftUI ideal size, keeping its top edge pinned under the status item
    /// and the whole panel inside the visible frame of the status item's screen.
    private func syncSize() {
        guard let panel, let anchor, let screen = anchor.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width = Theme.panelWidth
        let top = min(anchor.frame.minY - Self.gap, visible.maxY - Self.screenMargin)
        let maxHeight = max(1, top - visible.minY - Self.screenMargin)
        let height = sizing.height(clampedTo: maxHeight)
        let x = min(max(anchor.frame.midX - width / 2, visible.minX + Self.screenMargin),
                    visible.maxX - width - Self.screenMargin)

        let frame = NSRect(x: x, y: top - height, width: width, height: height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: Anchor

    private var anchor: Anchor? {
        if let frame = externalAnchor, let screen = Self.screen(containing: frame) { return (frame, screen) }
        if let anchor = delegate.statusItemAnchor(),
           let screen = anchor.screen ?? NSScreen.main, Self.isInMenuBar(anchor.frame, of: screen.frame) { return anchor }
        // Keep Finder reopen usable while the status item window is unavailable.
        guard let screen = NSScreen.main else { return nil }
        let frame = screen.visibleFrame
        return (NSRect(x: frame.midX, y: frame.maxY, width: 0, height: 0), screen)
    }

    /// macOS places a new status item shortly after launch. Until then its window sits at the bottom of the
    /// screen, where the panel would have no room. An automatically hidden menu bar can be above the screen.
    nonisolated static func isInMenuBar(_ frame: NSRect, of screen: NSRect) -> Bool {
        let tallestMenuBar: CGFloat = 60
        return frame.midY > screen.maxY - tallestMenuBar
    }

    private static func screen(containing frame: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
    }

    // MARK: Event monitors

    private func installMonitors() {
        removeMonitors()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, !self.belongsToAnchor(event) else { return }
                self.close()
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                if self.delegate.handleKey(event) { return true }
                guard event.type == .keyDown, event.keyCode == 53 else { return false }  // Escape
                self.close()
                return true
            }
            return consumed ? nil : event
        }
    }

    /// The status button handles its own click on mouse-up. Closing on the same click's mouse-down
    /// would immediately reopen the panel; the same goes for the external item that opened it.
    private func belongsToAnchor(_ event: NSEvent) -> Bool {
        let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        if delegate.statusItemAnchor()?.frame.contains(point) == true { return true }
        return event.type == .leftMouseDown && !event.modifierFlags.contains(.option)
            && externalAnchor?.contains(point) == true
    }

    private func removeMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        clickMonitor = nil
        keyMonitor = nil
    }
}
