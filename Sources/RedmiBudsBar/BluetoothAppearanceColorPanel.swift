import AppKit

/// Owns the application's native color panel only while an Appearance row is editing.
@MainActor
final class BluetoothAppearanceColorPanel: NSObject, NSWindowDelegate {
    private weak var activePanel: NSColorPanel?
    private var selection: ((BluetoothIconRGB) -> Void)?
    private var pendingPresentation: UUID?
    private let orderPanel: @MainActor (NSColorPanel) -> Void

    init(orderPanel: @escaping @MainActor (NSColorPanel) -> Void = { $0.makeKeyAndOrderFront(nil) }) {
        self.orderPanel = orderPanel
        super.init()
    }

    func presentAfterClosingPopover(color: NSColor, onSelection: @escaping (BluetoothIconRGB) -> Void) {
        dismiss()
        let ticket = UUID()
        pendingPresentation = ticket
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingPresentation == ticket else { return }
            self.pendingPresentation = nil
            self.present(color: color, onSelection: onSelection)
        }
    }

    private func present(color: NSColor, onSelection: @escaping (BluetoothIconRGB) -> Void) {
        let panel = NSColorPanel.shared
        // Setting the initial color is not a user edit.
        panel.setAction(nil)
        panel.setTarget(nil)
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = color
        selection = onSelection
        activePanel = panel
        panel.delegate = self
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        orderPanel(panel)
    }

    func dismiss() {
        pendingPresentation = nil
        guard let panel = activePanel else { return }
        detach(panel)
        panel.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = activePanel, (notification.object as? NSColorPanel) === panel else { return }
        detach(panel)
    }

    private func detach(_ panel: NSColorPanel) {
        activePanel = nil
        selection = nil
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.delegate = nil
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard sender === activePanel, let rgb = BluetoothIconRGB(color: sender.color) else { return }
        selection?(rgb)
    }
}
