import AppKit
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test func panelSwitchIgnoresStaleSamplesAndPendingResizeFromOlderHost() throws {
    var size = PanelSizing()
    let buds = size.replaceHost(initialHeight: 200)
    let step1 = size.measure(310, from: buds)
    #expect(step1)
    let queuedBuds = size.queueResize()
    let pendingBuds = try #require(queuedBuds)
    let bluetooth = size.replaceHost(initialHeight: 330)
    let step2 = size.measure(284, from: bluetooth)
    #expect(step2)
    let queuedBluetooth = size.queueResize()
    let pendingBluetooth = try #require(queuedBluetooth)
    let step3 = size.measure(310, from: buds)
    #expect(!step3)
    let step4 = size.beginResize(for: pendingBuds)
    #expect(!step4)
    let step5 = size.beginResize(for: pendingBluetooth)
    #expect(step5)
    #expect(size.height(clampedTo: 700) == 284)
    #expect(size.height(clampedTo: 210) == 210)

    let backToBuds = size.replaceHost(initialHeight: 200)
    _ = size.measure(310, from: backToBuds)
    let newBluetooth = size.replaceHost(initialHeight: 330)
    let step6 = size.measure(284, from: newBluetooth)
    #expect(step6)
    let step7 = size.measure(330, from: bluetooth)
    #expect(!step7)
    #expect(size.height(clampedTo: 700) == 284)

    var direct = PanelSizing()
    let directBluetooth = direct.replaceHost(initialHeight: 330)
    _ = direct.measure(284, from: directBluetooth)
    #expect(direct.height(clampedTo: 700) == size.height(clampedTo: 700))
}

@MainActor private func measuredBluetoothHeight(from hostHeight: CGFloat) async throws -> CGFloat {
    var measured: CGFloat?
    let content = BluetoothPanelChrome(onHeight: { measured = $0 }) {
        Text("Bluetooth").font(.title3)
        Text("Connected Devices")
        Text("Redmi Buds 6 Lite").frame(height: 40)
        Text("Paired Devices")
        Text("Bluetooth Speaker").frame(height: 40)
        Divider()
        Text("Bluetooth Settings…")
    }
    let host = NSHostingView(rootView: content)
    host.sizingOptions = []
    host.frame = NSRect(x: 0, y: 0, width: Theme.panelWidth, height: hostHeight)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    // No ordering on screen or touching Bluetooth.
    host.layoutSubtreeIfNeeded()
    let deadline = ContinuousClock.now.advanced(by: .seconds(1))
    while measured == nil && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
        host.layoutSubtreeIfNeeded()
    }
    return try #require(measured)
}

@Test @MainActor func actualAppKitHostMeasuresSameBluetoothContentInDifferentWindowHeights() async throws {
    let direct = try await measuredBluetoothHeight(from: 270)
    let leftPanelToRight = try await measuredBluetoothHeight(from: 330)
    let shortScreen = try await measuredBluetoothHeight(from: 170)
    #expect(direct == leftPanelToRight)
    #expect(direct == shortScreen)
    #expect(direct > 170 && direct < 270)
}

@Test func statusItemAnchorsThePanelOnlyOnceItIsInTheMenuBar() {
    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
    let second = NSRect(x: -1920, y: 200, width: 1920, height: 1080)
    func item(y: CGFloat) -> NSRect { NSRect(x: 900, y: y, width: 30, height: 24) }
    #expect(PanelController.isInMenuBar(item(y: 1085), of: screen))
    #expect(PanelController.isInMenuBar(item(y: 1117), of: screen))  // automatically hidden menu bar
    #expect(PanelController.isInMenuBar(item(y: 1256), of: second))
    #expect(!PanelController.isInMenuBar(item(y: 0), of: screen))
    #expect(!PanelController.isInMenuBar(item(y: -24), of: screen))
}
