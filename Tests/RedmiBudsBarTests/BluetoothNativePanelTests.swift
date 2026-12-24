import AppKit
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test func deviceTypeComesFromBluetoothClassRatherThanTheLabel() {
    typealias Kind = BluetoothMenuDeviceKind
    #expect(Kind.identify(major: 1, minor: 3, isKnownBuds: true) == .computer)
    #expect(Kind.identify(major: 2, minor: 3, isKnownBuds: true) == .phone)
    #expect(Kind.identify(major: 4, minor: 6, isKnownBuds: true) == .earbuds)
    #expect(Kind.identify(major: 4, minor: 6, isKnownBuds: false) == .headphones)
    #expect(Kind.identify(major: 4, minor: 5, isKnownBuds: false) == .speaker)
    #expect(Kind.identify(major: 5, minor: 0x10, isKnownBuds: false) == .keyboard)
    #expect(Kind.identify(major: 5, minor: 0x20, isKnownBuds: false) == .mouse)
    #expect(Kind.identify(major: 5, minor: 0x30, isKnownBuds: false) == .keyboardAndMouse)
    #expect(Kind.identify(major: 5, minor: 2, isKnownBuds: false) == .gameController)
    #expect(Kind.identify(major: 31, minor: 0, isKnownBuds: false) == .unknown)
    #expect(Kind.unknown.symbol != Kind.keyboard.symbol)
    #expect(Kind.earbuds.symbol == "headphones")
    #expect(Kind.headphones.symbol == Kind.earbuds.symbol)
}

@Test func compactMenuKeepsSeparateSameNamedRecords() {
    let a = BluetoothMenuDevice(id: "1", name: "Same", connected: false, supported: false)
    let b = BluetoothMenuDevice(id: "2", name: "Same", connected: true, supported: false)
    #expect(BluetoothMenuDevice.menuOrder([a, a, b]).map(\.id) == ["2", "1"])
}

@Test(requiresPanelRendering) @MainActor
func bluetoothNativeRowsRenderInBothAppearances() throws {
    let buds = BluetoothMenuDevice(id: "1", name: "Redmi Buds 6 Lite", connected: true, supported: true, kind: .earbuds)
    let phone = BluetoothMenuDevice(id: "2", name: "Redmi Note 9 Pro", connected: false, supported: false, kind: .phone)
    let unknown = BluetoothMenuDevice(id: "3", name: "Çok uzun isimli Bluetooth cihazı ve daha fazla metin", connected: false, supported: false)
    let speaker = BluetoothMenuDevice(id: "4", name: "Studio Speaker", connected: false, supported: true, kind: .speaker)
    for kind in BluetoothMenuDeviceKind.allCases {
        #expect(NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) != nil)
    }
    for (appearance, label) in [(ColorScheme.light, "light"), (.dark, "dark")] {
        let panel = VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bluetooth").font(.title3.weight(.semibold))
                Spacer()
                // Static preview only: ImageRenderer cannot draw the native NSView switch.
                Capsule().fill(Color.accentColor).frame(width: 42, height: 24)
                    .overlay(alignment: .trailing) { Circle().fill(.white).padding(3) }
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                BluetoothPanelDeviceRow(device: buds, changing: false, battery: BluetoothPanelBattery(left: 40, right: 40))
                BluetoothPanelDeviceRow(device: phone, changing: false, battery: nil)
                BluetoothPanelDeviceRow(device: unknown, changing: false, battery: nil)
                BluetoothPanelDeviceRow(device: speaker, changing: false, battery: nil)
            }
            Divider()
            Label("Bluetooth Settings…", systemImage: "gearshape").foregroundStyle(Color.accentColor)
        }
        .padding(15).frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
        .background(appearance == .dark ? Color(white: 0.14) : Color(white: 0.97))
        .environment(\.colorScheme, appearance)
        let renderer = ImageRenderer(content: panel)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == 660)
        #expect(image.height > 400 && image.height < 560)
        if let dir = ProcessInfo.processInfo.environment["REDMI_NATIVE_PANEL_RENDER_DIR"] {
            let out = URL(fileURLWithPath: dir, isDirectory: true)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent("Bluetooth-panel-\(label).png"))
        }
    }
}

@Test @MainActor func batteryPresentationUsesLowerLevelForTheBatteryIcon() {
    let thresholds = [0, 25, 50, 75, 100]
    for level in thresholds {
        let battery = BluetoothPanelBattery(left: 100, right: level)
        #expect(battery.symbol == "battery.\(level)percent")
        #expect(NSImage(systemSymbolName: battery.symbol, accessibilityDescription: nil) != nil)
    }
    #expect(BluetoothPanelBattery(left: 40, right: 40).label == "40%")
}
