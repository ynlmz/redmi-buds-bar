import SwiftUI

/// The settings overview is available even when no earbuds are connected.
struct SettingsPage: View {
    let model: BudsViewModel
    @Binding var iconStyle: MenuBarIconStyle
    let appearance: BluetoothIconAppearance
    let configuredShortcuts: Int
    let openShortcuts: () -> Void
    let openAppearance: () -> Void
    @AppStorage(LowBatteryNotifier.defaultsKey) private var lowBattery = true
    @State private var launchAtLogin = LaunchAtLogin.status

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            RowGroup(title: tr("Menu bar")) {
                MenuBarIconSetting(style: $iconStyle, appearance: appearance, openAppearance: openAppearance)
                RowDivider()
                MenuBarBatterySetting().groupRow()
            }
            RowGroup(title: tr("Controls")) {
                if model.pairedDevices.count > 1 {
                    devicePicker.groupRow()
                    RowDivider()
                }
                NavigationRow(title: tr("Keyboard shortcuts"), symbol: "keyboard",
                              value: configuredShortcuts == 0 ? tr("Not set") : configuredShortcuts.formatted(),
                              identifier: "settings-shortcuts", open: openShortcuts)
                RowDivider()
                BluetoothPowerSetting().groupRow()
            }
            RowGroup(title: tr("General")) {
                AppLanguageSetting(localizer: .shared).groupRow()
                RowDivider()
                SettingToggle(title: tr("Low battery notification (below 15%)"), isOn: lowBattery) { lowBattery = $0 }
                    .groupRow()
                RowDivider()
                launchSetting.groupRow()
            }
            VStack(alignment: .leading, spacing: 8) {
                if isUntestedModel {
                    Note(text: tr("Support for this model has not been tested on hardware."), symbol: "info.circle")
                }
                footer
            }
        }
    }

    private var isUntestedModel: Bool {
        model.connection == .connected && !model.budsModel.isTestedOnHardware && model.budsModel.id != .buds6Lite
    }

    private var devicePicker: some View {
        SettingsMenuRow(title: tr("Device"), value: model.deviceName, identifier: "selected-device",
                        options: model.pairedDevices.map(\.id),
                        label: { id in model.pairedDevices.first { $0.id == id }?.name ?? id },
                        selection: Binding(get: { model.selectedDeviceID ?? "" }, set: model.selectDevice))
    }

    private var launchSetting: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingToggle(title: tr("Launch at login"), isOn: launchAtLogin != .off) { newValue in
                LaunchAtLogin.setEnabled(newValue)
                launchAtLogin = LaunchAtLogin.status
            }
            if launchAtLogin == .needsApproval {
                HStack(alignment: .firstTextBaseline) {
                    Note(text: tr("macOS needs your approval first."), tone: .warning)
                    Spacer(minLength: 4)
                    Button(tr("Open Login Items"), action: LaunchAtLogin.openSystemSettings).controlSize(.small)
                }
            }
        }
    }

    /// Issue reports ask for these versions, so they can be selected and copied.
    private var footer: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: "RedmiBudsBar \(version)")
                }
                if let firmware = model.state.firmware { Text(tr("Earbuds firmware %@", firmware)) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            Spacer()
            Button(tr("Quit")) { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
                .controlSize(.small)
        }
    }
}
