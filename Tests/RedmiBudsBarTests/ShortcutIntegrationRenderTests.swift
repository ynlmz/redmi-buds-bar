import AppKit
import BudsProtocol
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test(requiresPanelRendering) @MainActor
func combinedShortcutsFitTheRealPanelWidthWithAllThreeDeviceActions() throws {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let localizer = Localizer.shared, originalLanguage = localizer.choice
    defer { localizer.choice = originalLanguage }

    // Use the same header and editor as the status item, with fake hardware and no radio calls.
    let transport = RFCOMMTransport()
    let preferences = NoiseShortcutPreferences(defaults: fixture.defaults)
    let model = BudsViewModel(transport: transport, monitorConnections: false,
                              noiseShortcutPreferences: preferences, writeFrame: { _ in true })
    transport.onEvent?(.data(Message(type: .earbudsRequest, opcode: .authConfirm, sequence: 0).encode()))
    let name = Array("Redmi Buds 6 Lite".utf8)
    transport.onEvent?(.data(Message(type: .response, opcode: .getDeviceInfo, sequence: 0,
                                     payload: [UInt8(name.count + 1), 0] + name).encode()))
    let audio = BluetoothMenuDevice(id: "00-00-00-00-00-01", name: "Redmi Buds 6 Lite", connected: true, supported: true)
    let speaker = BluetoothMenuDevice(id: "00-00-00-00-00-02", name: "Studio Speaker", connected: false, supported: true)
    let menu = BluetoothDeviceMenu(powerOptIn: { false }, hasPowerHelper: { false },
                                   runPower: { _ in Issue.record("Render called the radio"); return false },
                                   defaults: fixture.defaults, pairedEndpoints: {
        [audio, speaker].map { row in
            PairedAudioEndpoint(row: row,
                                open: { _ in Issue.record("Render tried to connect"); return -1 },
                                close: { Issue.record("Render tried to disconnect"); return -1 })
        }
    })
    menu.refreshPairedDevices()
    menu.shortcutTargets.choose(speaker, for: .connectDevice)
    menu.shortcutTargets.choose(audio, for: .disconnectDevice)
    menu.shortcutTargets.choose(speaker, for: .toggleDevice)
    fixture.record(.noiseMode, fixture.event("n", code: 45, flags: [.control, .option]))
    fixture.record(.connectDevice, fixture.event("j", code: 38, flags: [.control, .option]))
    fixture.record(.disconnectDevice, fixture.event("k", code: 40, flags: [.control, .option]))
    fixture.record(.toggleDevice, fixture.event("u", code: 32, flags: [.control, .option]))

    let output = ProcessInfo.processInfo.environment["REDMI_BUDS_COMBINED_SHORTCUT_RENDER_DIR"]
        .map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    for language in [Localizer.Choice.english, .turkish, .spanish] {
        localizer.choice = language
        for scheme in [ColorScheme.light, .dark] {
            var collapsedHeight = 0
            for expanded in [false, true] {
                let panel = VStack(spacing: 12) {
                    PanelHeader(model: model, page: .shortcuts, navigate: { _ in })
                    ShortcutsSettings(
                        shortcuts: fixture.shortcuts, powerEnabled: true, helperAvailable: true,
                        noiseCycleSetting: NoiseShortcutCycleSetting(preferences: preferences,
                                                                   supportedModes: model.noiseShortcutSupportedModes),
                        deviceShortcuts: DeviceShortcutsCard(menu: menu, shortcuts: fixture.shortcuts, initiallyExpanded: expanded)
                    )
                }
                .padding(14)
                .frame(width: Theme.panelWidth)
                .fixedSize(horizontal: false, vertical: true)
                .background(scheme == .dark ? Color(white: 0.14) : Color(white: 0.97))
                .environment(\.colorScheme, scheme)
                .environment(\.locale, localizer.locale)

                let image = try #require(ImageRenderer(content: panel).cgImage)
                #expect(image.width == Int(Theme.panelWidth))
                if expanded {
                    #expect(image.height > collapsedHeight + 70)
                    #expect(image.height < 680)
                } else {
                    collapsedHeight = image.height
                    #expect(image.height < 535)
                }
                if let output {
                    let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    let appearance = scheme == .dark ? "dark" : "light"
                    let disclosure = expanded ? "expanded" : "collapsed"
                    try data.write(to: output.appendingPathComponent("\(language.rawValue)-\(appearance)-\(disclosure).png"))
                }
            }
        }
    }
}
