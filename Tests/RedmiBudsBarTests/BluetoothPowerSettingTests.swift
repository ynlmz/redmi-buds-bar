import Foundation
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test @MainActor func powerSettingAndInfoRenderAtPanelWidth() {
    let setting = ImageRenderer(content: BluetoothPowerSetting().frame(width: 285).padding())
    let info = ImageRenderer(content: BluetoothPowerHelp())
    #expect(setting.cgImage?.width ?? 0 >= 285)
    #expect(info.cgImage?.width == 266)
    #expect(info.cgImage?.height ?? 0 > 80)
}

@Test func bluetoothPowerSettingHasLocalizedAccessibleCopy() throws {
    let resources = try #require(Localizer.resourceBundle())
    let keys = [
        "Bluetooth power control", "Experimental", "Bluetooth power control (experimental)",
        "About Bluetooth power control",
        "Choose Bluetooth under Menu bar icon, then right-click the Bluetooth icon to open its panel.",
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
