import AppKit
import BudsProtocol
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test @MainActor func backWalksUpOnePageAndClosingStartsOver() {
    let navigation = PanelNavigation()
    for (page, parent) in [(PanelPage.shortcuts, PanelPage.settings), (.settings, .controls),
                           (.equalizerEditor, .equalizer), (.equalizer, .controls)] {
        navigation.page = page
        navigation.back()
        #expect(navigation.page == parent)
    }
    navigation.page = .shortcuts
    navigation.panelDidClose()
    #expect(navigation.page == .controls)
    navigation.page = .equalizerEditor
    navigation.panelDidClose()
    #expect(navigation.page == .equalizerEditor)  // an unsaved curve is still there on return
    navigation.page = .equalizerEditor
    navigation.editorDidClose()
    #expect(navigation.page == .controls)
    navigation.page = .settings
    navigation.editorDidClose()
    #expect(navigation.page == .settings)
}

@Test func shortcutsAndAccessibleControlsAreTranslatedForEverySupportedLanguage() throws {
    let keys = [
        "Keyboard shortcuts", "Switch noise mode",
        "Turn Bluetooth on", "Turn Bluetooth off", "Toggle Bluetooth",
        "Enable Bluetooth power control in Settings to use these shortcuts.", "Install blueutil to use Bluetooth power shortcuts.",
        "Turning Bluetooth off disconnects all Bluetooth devices.", "Bluetooth power shortcuts unavailable",
        "Already used for “%@”.", "Record…", "Set shortcut for %@", "Clear shortcut for %@",
        "Choose another combination to keep this standard shortcut available.",
        "Cycle order", "Choose available modes", "Keep at least two modes selected.", "Connect your earbuds to choose modes.",
        "These earbuds don't support switching between two noise modes.",
        "The selected modes aren't available on these earbuds.",
        "Device connections", "Connect to device", "Disconnect device", "Toggle device connection",
        "Connecting", "Connecting...", "Expanded", "Collapsed", "Audio device for %@",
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
            var collapsedPairHeight = 0
            var collapsedThreeHeight = 0
            for configuration in ["active", "paused", "alternate-pair", "all-three", "incompatible",
                                  "unsupported", "offline", "editing", "expanded-pair", "expanded-three"] {
                fixture.defaults.removeObject(forKey: NoiseShortcutPreferences.defaultsKey)
                fixture.defaults.removeObject(forKey: NoiseShortcutPreferences.legacyDefaultsKey)
                if configuration == "alternate-pair" || configuration == "incompatible" {
                    fixture.defaults.set("transparency-off", forKey: NoiseShortcutPreferences.legacyDefaultsKey)
                }
                let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
                if configuration == "all-three" || configuration == "expanded-three" {
                    preferences.setMode(.off, selected: true, supportedModes: AmbientSoundMode.allCases)
                }
                if configuration == "editing" { fixture.shortcuts.beginRecording(.bluetoothToggle) }
                else { fixture.shortcuts.cancelRecording() }
                let modes: [AmbientSoundMode]?
                switch configuration {
                case "offline": modes = nil
                case "unsupported": modes = []
                case "incompatible": modes = [.noiseCancelling, .transparency]
                default: modes = AmbientSoundMode.allCases
                }
                let cycle = NoiseShortcutCycleSetting(preferences: preferences, supportedModes: modes,
                    initiallyExpanded: configuration.hasPrefix("expanded"))
                let body = ShortcutsSettings(shortcuts: fixture.shortcuts, powerEnabled: configuration != "paused",
                                             helperAvailable: true, noiseCycleSetting: cycle)
                    .padding(14).frame(width: Theme.panelWidth).fixedSize(horizontal: false, vertical: true)
                    .background(scheme == .dark ? Color(white: 0.14) : Color(white: 0.97))
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, locale.locale)
                let renderer = ImageRenderer(content: body)
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(Theme.panelWidth))
                #expect((210..<565).contains(image.height))
                switch configuration {
                case "active": collapsedPairHeight = image.height
                case "all-three": collapsedThreeHeight = image.height
                case "expanded-pair": #expect((70..<119).contains(image.height - collapsedPairHeight))
                case "expanded-three": #expect((70..<119).contains(image.height - collapsedThreeHeight))
                default: break
                }
                if let output {
                    let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    let mode = scheme == .dark ? "dark" : "light"
                    try data.write(to: output.appendingPathComponent("\(language.rawValue)-\(mode)-\(configuration).png"))
                }
            }
        }
    }
}
