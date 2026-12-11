import AppKit
import BudsProtocol
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test func shortcutsBackNavigationKeepsSettingsAsParent() {
    #expect(BudsPanelPage.shortcuts.back == .settings)
    #expect(BudsPanelPage.settings.back == .controls)
}

@Test func shortcutsAndAccessibleControlsAreTranslatedForEverySupportedLanguage() throws {
    let keys = [
        "Keyboard shortcuts", "Select an action and record a key combination.", "Switch noise mode",
        "Turn Bluetooth on", "Turn Bluetooth off", "Toggle Bluetooth",
        "Enable Bluetooth power control in Settings to use these shortcuts.", "Install blueutil to use Bluetooth power shortcuts.",
        "Turning Bluetooth off disconnects all Bluetooth devices.", "Bluetooth power shortcuts unavailable",
        "Already used for “%@”.", "Record…", "Set shortcut for %@", "Clear shortcut for %@",
        "Choose another combination to keep this standard shortcut available.",
        "Between", "Noise mode pair", "Choose modes…", "%@ and %@", "Connect your earbuds to choose modes.",
        "These earbuds don't support switching between two noise modes.",
        "The selected modes aren't available on these earbuds.",
        "Device connections", "Connect to device", "Disconnect device", "Audio device for %@",
        "Choose audio device…", "%@ (unavailable)", "No paired audio devices", "Remove device and shortcut",
        "Use keyboard shortcuts to control Bluetooth, or choose the Bluetooth menu bar icon and right-click it to open its panel."
    ]
    let resources = try #require(Localizer.resourceBundle())
    for code in Localizer.supported {
        let path = try #require(resources.path(forResource: code, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        for key in keys {
            let value = bundle.localizedString(forKey: key, value: "MISSING", table: nil)
            #expect(value != "MISSING")
            #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count)
        }
    }
}

@Test(requiresPanelRendering) @MainActor func shortcutsRenderAtProductionWidthAcrossLanguagesThemesAndEditingStates() throws {
    let locale = Localizer.shared, original = locale.choice
    defer { locale.choice = original }
    let output = ProcessInfo.processInfo.environment["REDMI_BUDS_SHORTCUT_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    for language in [Localizer.Choice.english, .turkish, .spanish] {
        locale.choice = language
        for scheme in [ColorScheme.light, .dark] {
            let fixture = ShortcutsFixture()
            defer { fixture.cleanup() }
            let n = fixture.event("n", code: 45, flags: [.control, .option, .command])
            fixture.record(.noiseMode, n)
            let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
            for configuration in ["active", "paused", "custom-pair", "incompatible-pair", "unavailable", "offline", "editing"] {
                if configuration == "custom-pair" { preferences.select(.transparencyOff, supportedModes: AmbientSoundMode.allCases) }
                if configuration == "editing" { fixture.shortcuts.beginRecording(.bluetoothToggle) }
                let modes: [AmbientSoundMode]?
                switch configuration {
                case "offline": modes = nil
                case "unavailable": modes = []
                case "incompatible-pair": modes = [.noiseCancelling, .transparency]
                default: modes = AmbientSoundMode.allCases
                }
                let noisePair = NoiseShortcutPairSetting(preferences: preferences, supportedModes: modes)
                let body = ShortcutsSettings(shortcuts: fixture.shortcuts, powerEnabled: configuration != "paused",
                                             helperAvailable: true, noisePairSetting: noisePair)
                    .padding(14).frame(width: Theme.panelWidth).fixedSize(horizontal: false, vertical: true)
                    .background(scheme == .dark ? Color(white: 0.14) : Color(white: 0.97))
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, locale.locale)
                let renderer = ImageRenderer(content: body)
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(Theme.panelWidth))
                #expect((210..<530).contains(image.height))
                if let output {
                    let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    let mode = scheme == .dark ? "dark" : "light"
                    try data.write(to: output.appendingPathComponent("\(language.rawValue)-\(mode)-\(configuration).png"))
                }
            }
        }
    }
}
