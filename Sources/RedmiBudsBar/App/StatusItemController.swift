import AppKit
import BudsProtocol

/// Draws the menu bar item and reports how it was clicked. It never decides what a click opens.
@MainActor
final class StatusItemController: NSObject {
    enum Click { case primary, secondary, option }

    private enum Artwork: Equatable {
        case earbuds(ring: Int?)
        case bluetooth(BluetoothIconLook, BluetoothIconSize, ring: Int?)
    }

    /// `earbuds` exists on recent SF Symbols versions; fall back to headphones otherwise.
    private static let symbolName: String =
        NSImage(systemSymbolName: "earbuds", accessibilityDescription: nil) != nil ? "earbuds" : "headphones"

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let appearance: BluetoothIconAppearanceStore
    private var artwork: Artwork?
    private var lastKnownBluetoothState = BluetoothIconState.poweredOff

    var onClick: ((Click) -> Void)?
    /// The item changed width, so a panel anchored to it has to move along.
    var onWidthChange: (() -> Void)?

    init(appearance: BluetoothIconAppearanceStore) {
        self.appearance = appearance
        super.init()
        // The menu bar is the app’s primary entry point; never read the old hide-icon preference.
        item.isVisible = true
        guard let button = item.button else { return }
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    var anchor: PanelController.Anchor? {
        guard item.isVisible, let button = item.button, let window = button.window else { return nil }
        return (window.convertToScreen(button.convert(button.bounds, to: nil)), window.screen)
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            onClick?(.secondary)
        } else if NSEvent.modifierFlags.contains(.option) || event?.modifierFlags.contains(.option) == true {
            onClick?(.option)
        } else {
            onClick?(.primary)
        }
    }

    // MARK: Rendering

    func update(battery: StatusBatteryPresentation, iconStyle: MenuBarIconStyle, bluetooth: NativeBluetoothStatus.Snapshot) {
        guard let button = item.button else { return }
        let description = updateIcon(button, style: iconStyle, bluetooth: bluetooth, ring: battery.ringPercent)
        let tooltip = battery.detail.map { description + "\n" + $0 } ?? description
        if button.toolTip != tooltip { button.toolTip = tooltip }
        let label = battery.percentage.map { tr("%@, Earbuds battery %@", description, $0) } ?? description
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }

        let title = battery.title
        if !button.attributedTitle.isEqual(to: title) {
            button.attributedTitle = title
            onWidthChange?()
        }
    }

    private func updateIcon(_ button: NSStatusBarButton, style: MenuBarIconStyle,
                            bluetooth snapshot: NativeBluetoothStatus.Snapshot, ring: Int?) -> String {
        let next: Artwork
        let description: String
        switch style {
        case .earbuds:
            next = .earbuds(ring: ring)
            description = "REDMI Buds"
        case .bluetooth:
            if let known = BluetoothIconState(powerOn: snapshot.powerOn, hasConnectedBuds: snapshot.hasConnectedBuds) {
                lastKnownBluetoothState = known
            }
            next = .bluetooth(appearance.displayedLook(for: lastKnownBluetoothState), appearance.value.size, ring: ring)
            description = snapshot.status.summary
        }
        guard artwork != next else { return description }
        artwork = next
        let previousSize = button.image?.size
        button.image = image(for: next, description: description)
        if button.image?.size != previousSize { onWidthChange?() }
        return description
    }

    private func image(for artwork: Artwork, description: String) -> NSImage? {
        switch artwork {
        case .earbuds(let ring):
            let glyph = NSImage(systemSymbolName: Self.symbolName, accessibilityDescription: description)
            guard let glyph, let ring else { return glyph }
            return StatusBatteryRing.integrating(with: glyph, percent: ring)
        case .bluetooth(let look, let size, let ring):
            return BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: ring)
        }
    }
}

extension MenuBarBluetoothStatus {
    var summary: String {
        switch self {
        case .off: tr("Bluetooth is off")
        case .on: tr("Bluetooth is on · No connected devices")
        case .connected: tr("Bluetooth is on · Devices connected")
        case .unavailable: tr("Bluetooth status unavailable")
        }
    }
}
