#if DEBUG  // SimulatedEarbuds is not part of release builds.
import AppKit
import BudsProtocol
import SwiftUI
import Testing
@testable import RedmiBudsBar

/// Renders the real panel with simulated earbuds in every state a user can reach.
/// Set RBB_GALLERY_DIR to write the images.
@Suite @MainActor struct PanelGalleryTests {
    struct Scene {
        let name: String
        var hardware = SimulatedEarbuds.Hardware()
        var connects = true
        var iconStyle = MenuBarIconStyle.earbuds
        var prepare: @MainActor (Stage) -> Void = { _ in }
    }

    @MainActor final class Stage {
        let fixture = ShortcutsFixture()
        let earbuds: SimulatedEarbuds
        let model: BudsViewModel
        let navigation = PanelNavigation()
        let equalizer: EqualizerWorkspace
        let menu: BluetoothDeviceMenu

        init(_ scene: Scene) {
            earbuds = SimulatedEarbuds(scene.hardware)
            earbuds.isPaired = scene.name != "not-paired"
            model = earbuds.makeModel(preferences: NoiseShortcutPreferences(defaults: fixture.defaults))
            equalizer = EqualizerWorkspace(defaults: fixture.defaults)
            menu = BluetoothDeviceMenu(powerOptIn: { false }, hasPowerHelper: { false }, runPower: { _ in false },
                                       defaults: fixture.defaults, pairedEndpoints: { [] })
            fixture.defaults.set(scene.iconStyle.rawValue, forKey: MenuBarIconStyle.defaultsKey)
            if scene.connects { earbuds.connect() }
            scene.prepare(self)
        }

        func render(_ scheme: ColorScheme) throws -> NSBitmapImageRep {
            let view = PanelContent(model: model, navigation: navigation, equalizer: equalizer, shortcuts: fixture.shortcuts,
                                    deviceMenu: menu, bluetoothAppearance: BluetoothIconAppearanceStore(defaults: fixture.defaults))
                .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
                .environment(\.colorScheme, scheme)
                .defaultAppStorage(fixture.defaults)
            return try nativePanelBitmap(view, scheme: scheme)
        }
    }

    private static func buds(_ name: String, battery: [UInt8] = [85, 62, 0xDA], equalizer: CustomEqualizerPreset? = nil,
                             mode: AmbientSoundMode = .noiseCancelling) -> SimulatedEarbuds.Hardware {
        var hardware = SimulatedEarbuds.Hardware()
        hardware.name = name
        hardware.battery = battery
        hardware.noiseMode = mode
        if let equalizer {
            hardware.config[.equalizerPreset] = [EqualizerPreset.custom.rawValue]
            hardware.config[.equalizerCurve] = SimulatedEarbuds.Hardware.curveData(equalizer.curve)
        }
        return hardware
    }

    private static let scenes: [Scene] = [
        Scene(name: "controls-lite", hardware: buds("Redmi Buds 6 Lite", battery: [62, 61, 0xFF])) { $0.model.refresh(); $0.earbuds.deliver() },
        Scene(name: "controls-buds8", hardware: buds("REDMI Buds 8", equalizer: .rock)),
        Scene(name: "controls-5pro", hardware: buds("Redmi Buds 5 Pro", battery: [0x92, 9, 40], mode: .transparency)),
        Scene(name: "controls-pending", hardware: buds("REDMI Buds 8")) { $0.model.setNoiseMode(.transparency) },
        Scene(name: "controls-active-model", hardware: buds("Redmi Buds 6 Active")),
        Scene(name: "connecting", connects: false),
        Scene(name: "not-paired", connects: false),
        Scene(name: "disconnected") { $0.model.pauseAutomaticReconnect(id: "simulated") },
        Scene(name: "equalizer", hardware: buds("REDMI Buds 8", equalizer: .rock)) { $0.navigation.page = .equalizer },
        Scene(name: "equalizer-lite", hardware: buds("Redmi Buds 6 Lite")) { $0.navigation.page = .equalizer },
        Scene(name: "equalizer-personal", hardware: buds("REDMI Buds 8", equalizer: .bassBoost)) { stage in
            _ = stage.equalizer.save("Late night podcasts on the train", curve: CustomEqualizerPreset.night.curve)
            _ = stage.equalizer.save("Mine", curve: CustomEqualizerPreset.electronic.curve)
            if let old = stage.equalizer.library.presets.last { stage.equalizer.delete(old) }
            stage.navigation.page = .equalizer
        },
        Scene(name: "equalizer-applying", hardware: buds("REDMI Buds 8", equalizer: .rock)) {
            $0.navigation.page = .equalizer
            $0.model.applyCustomPreset(.night)
        },
        Scene(name: "editor", hardware: buds("REDMI Buds 8", equalizer: .rock)) {
            $0.equalizer.draft = .init(title: CustomEqualizerPreset.rock.title, suggestedName: "",
                                       session: .init(original: .custom(CustomEqualizerPreset.rock.curve), isLive: true))
            $0.navigation.page = .equalizerEditor
        },
        Scene(name: "gestures", hardware: buds("Redmi Buds 5 Pro")) { $0.navigation.page = .gestures },
        Scene(name: "find", hardware: buds("REDMI Buds 8")) { $0.navigation.page = .find },
        Scene(name: "find-playing", hardware: buds("REDMI Buds 8")) { $0.model.toggleFind(.left); $0.navigation.page = .find },
        Scene(name: "settings", hardware: buds("Redmi Buds 5 Pro"), iconStyle: .bluetooth) { $0.navigation.page = .settings },
        Scene(name: "shortcuts") { stage in
            stage.fixture.record(.noiseMode, stage.fixture.event("n", code: 45, flags: [.control, .option]))
            stage.navigation.page = .shortcuts
        },
        Scene(name: "appearance", iconStyle: .bluetooth) { $0.navigation.page = .appearance },
    ]

    @Test(requiresPanelRendering, arguments: [Localizer.Choice.english, .turkish, .spanish])
    func everyPageFitsInBothAppearances(language: Localizer.Choice) throws {
        let localizer = Localizer.shared, original = localizer.choice
        defer { localizer.choice = original }
        let output = ProcessInfo.processInfo.environment["RBB_GALLERY_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        localizer.choice = language
        for scene in Self.scenes {
            for scheme in [ColorScheme.light, .dark] {
                let stage = Stage(scene)
                defer { stage.fixture.cleanup() }
                let bitmap = try stage.render(scheme)
                #expect(bitmap.size.width == Theme.panelWidth)
                #expect((110..<680).contains(bitmap.size.height), "\(scene.name) is \(bitmap.size.height) pt high")
                guard let output else { continue }
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                let tone = scheme == .dark ? "dark" : "light"
                try png.write(to: output.appendingPathComponent("\(scene.name)-\(language.rawValue)-\(tone).png"))
            }
        }
    }
}
#endif
