import BudsProtocol
import SwiftUI

/// Reports content height independently of the window's scroll viewport.
struct PanelView: View {
    let content: PanelContent
    let onContentHeightChange: (CGFloat) -> Void

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                onContentHeightChange(height)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Theme.panelWidth)
    }
}

/// Routes between the pages of the panel.
struct PanelContent: View {
    let model: BudsViewModel
    let navigation: PanelNavigation
    let equalizer: EqualizerWorkspace
    let shortcuts: GlobalShortcuts
    let deviceMenu: BluetoothDeviceMenu
    let bluetoothAppearance: BluetoothIconAppearanceStore
    @AppStorage(Blueutil.preferenceKey) private var powerEnabled = false
    @AppStorage(MenuBarIconStyle.defaultsKey) private var iconStyle = MenuBarIconStyle.earbuds
    @AppStorage(MenuBarBatteryStyle.defaultsKey) private var batteryStyle = MenuBarBatteryStyle.current
    private let localizer = Localizer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelHeader(model: model, page: page, title: page == .equalizerEditor ? equalizer.draft?.title : nil,
                        navigate: { navigation.page = $0 })
            content
        }
        .padding(Theme.margin)
        .frame(width: Theme.panelWidth, alignment: .leading)
        .environment(\.locale, localizer.locale)
    }

    /// The page that can actually be shown now. The requested page returns once it is available again.
    private var page: PanelPage {
        if navigation.page.needsConnection, model.connection != .connected { return .controls }
        switch navigation.page {
        case .equalizerEditor where equalizer.draft == nil: return .equalizer
        case .appearance where iconStyle != .bluetooth: return .settings
        case let page: return page
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .controls:
            if model.connection == .connected {
                ControlsPage(model: model, activeEqualizer: activeEqualizerTitle) { navigation.page = $0 }
            } else {
                OfflinePage(model: model, openBluetoothSettings: deviceMenu.showSettings)
            }
        case .equalizer:
            EqualizerPage(model: model, workspace: equalizer) { navigation.page = .equalizerEditor }
        case .equalizerEditor:
            EqualizerEditorPage(model: model, workspace: equalizer) { navigation.page = .equalizer }
        case .gestures:
            GesturesPage(model: model)
        case .find:
            FindPage(model: model)
        case .settings:
            SettingsPage(model: model, iconStyle: $iconStyle, appearance: bluetoothAppearance.value,
                         configuredShortcuts: shortcuts.configuredCount,
                         openShortcuts: { navigation.page = .shortcuts }, openAppearance: { navigation.page = .appearance })
        case .shortcuts:
            ShortcutsSettings(
                shortcuts: shortcuts, powerEnabled: powerEnabled,
                helperAvailable: powerEnabled && deviceMenu.helperAvailable,
                noiseCycleSetting: NoiseShortcutCycleSetting(preferences: model.noiseShortcutPreferences,
                                                             supportedModes: model.noiseShortcutSupportedModes),
                deviceShortcuts: DeviceShortcutsCard(menu: deviceMenu, shortcuts: shortcuts)
            )
        case .appearance:
            BluetoothAppearanceSettings(store: bluetoothAppearance, batteryStyle: batteryStyle)
        }
    }

    private var activeEqualizerTitle: String? {
        ActiveEqualizer(state: model.state, library: equalizer.library,
                        preferredPersonalID: model.confirmedPersonalPresetID).title
    }
}
