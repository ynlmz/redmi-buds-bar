import AppKit

/// A frame-based toast: SwiftUI hosting views can try to resize their window during AppKit's layout pass.
@MainActor
final class ShortcutFeedbackPanel {
    private let panel: NSPanel
    private let label: NSTextField
    private let spinner = NSProgressIndicator()
    private let reduceMotion: @MainActor () -> Bool
    private let present: @MainActor (NSPanel) -> Void
    private var connecting = false
    private var dismissTask: Task<Void, Never>?

    init(reduceMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
         present: @escaping @MainActor (NSPanel) -> Void = { $0.orderFrontRegardless() }) {
        self.reduceMotion = reduceMotion
        self.present = present
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.alignment = .center

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 15
        background.layer?.masksToBounds = true
        background.addSubview(label)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true
        spinner.sizeToFit()
        background.addSubview(spinner)

        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = background
    }

    func show(_ feedback: DeviceShortcutFeedback) {
        switch feedback {
        case .message(let message):
            show(message)
        case .connecting:
            guard !connecting else { return }
            connecting = true
            let animate = !reduceMotion()
            display(animate ? tr("Connecting") : tr("Connecting..."), animate: animate)
        case .finishedConnecting(let message):
            connecting = false
            spinner.stopAnimation(nil)
            spinner.isHidden = true
            show(message)
        }
    }

    func show(_ message: String) {
        // Noise, power and other shortcut notices cannot dismiss the active connection HUD.
        guard !connecting else { return }
        display(message, animate: false)
    }

    private func display(_ message: String, animate: Bool) {
        dismissTask?.cancel()
        dismissTask = nil
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { panel.orderOut(nil); return }
        label.stringValue = message
        label.sizeToFit()
        let leading = animate ? spinner.frame.width + 7 : 0
        let height = max(label.frame.height, animate ? spinner.frame.height : 0) + 18
        let size = NSSize(width: label.frame.width + 32 + leading, height: height)
        label.setFrameOrigin(NSPoint(x: 16 + leading, y: (height - label.frame.height) / 2))
        if animate {
            spinner.setFrameOrigin(NSPoint(x: 16, y: (height - spinner.frame.height) / 2))
            spinner.isHidden = false
        }

        let visible = screen.visibleFrame
        panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.minY + 48,
                              width: size.width, height: size.height), display: false)
        present(panel)
        if animate { spinner.startAnimation(nil) }
        guard !connecting else { return }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.panel.orderOut(nil)
        }
    }
}
