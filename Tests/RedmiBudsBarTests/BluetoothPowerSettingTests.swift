import Foundation
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test(requiresPanelRendering) @MainActor func powerSettingAndInfoRenderAtPanelWidth() throws {
    // Theme panel width minus the outer panel and inner card insets.
    let width = Theme.panelWidth - 56
    let actual = try #require(ImageRenderer(content: BluetoothPowerSetting().frame(width: width)).cgImage)
    let standard = try #require(ImageRenderer(content:
        SettingToggle(title: "Low battery notification (below 15%)", isOn: false, onChange: { _ in })
            .frame(width: width)
    ).cgImage)
    #expect(actual.width == standard.width)
    #expect(actual.height == standard.height)
    let info = try #require(ImageRenderer(content: BluetoothPowerHelp()).cgImage)
    #expect(info.width == 266 && info.height > 80)
}

@Test(requiresPanelRendering) @MainActor func localizedSwitchRowsStayOnOneLineInBothAppearances() throws {
    let resources = try #require(Localizer.resourceBundle())
    let width = Theme.panelWidth - 56
    for language in ["en", "es", "tr"] {
        let path = try #require(resources.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let power = bundle.localizedString(forKey: "Bluetooth power control", value: nil, table: nil)
        for scheme in [ColorScheme.light, .dark] {
            let view = SettingSwitchRow(title: power, accessibilityTitle: power, isOn: .constant(true)) {
                Image(systemName: "info.circle").frame(width: 21, height: 24)
            }.frame(width: width).environment(\.colorScheme, scheme)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(CGFloat(image.width) == width)
            #expect(image.height == 24)
        }
    }
}

@Test func bluetoothPowerSettingHasLocalizedAccessibleCopy() throws {
    let resources = try #require(Localizer.resourceBundle())
    let keys = [
        "Bluetooth power control", "Bluetooth power control (experimental)",
        "About Bluetooth power control",
        "Use keyboard shortcuts to control Bluetooth, or choose the Bluetooth menu bar icon and right-click it to open its panel.",
        "Power controls require blueutil to be installed. Turning Bluetooth off disconnects all Bluetooth devices.",
        "The Bluetooth Settings link is always available.",
    ]
    for language in ["en", "es", "tr"] {
        let path = try #require(resources.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        for key in keys {
            #expect(bundle.localizedString(forKey: key, value: "MISSING", table: nil) != "MISSING")
        }
    }
}
