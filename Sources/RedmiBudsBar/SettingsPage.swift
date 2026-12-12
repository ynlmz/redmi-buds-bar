import SwiftUI

/// The settings overview is available even when no earbuds are connected.
struct SettingsPage: View {
    let model: BudsViewModel
    @Binding var iconStyle: MenuBarIconStyle
    let appearance: BluetoothIconAppearance
    let configuredShortcuts: Int
    let openShortcuts: () -> Void
    let openAppearance: () -> Void
    @AppStorage(BudsViewModel.lowBatteryDefaultsKey) private var lowBattery = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Card(title: tr("Menu bar")) {
                MenuBarIconSetting(style: $iconStyle, appearance: appearance, openAppearance: openAppearance)
                MenuBarBatterySetting()
            }
            Card(title: tr("Controls")) {
                if model.pairedDevices.count > 1 { devicePicker }
                if model.connection == .connected && !model.budsModel.isTestedOnHardware
                    && model.budsModel.id != .buds6Lite {
                    Text(tr("Support for this model has not been tested on hardware."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                BluetoothPowerSetting()
                Divider()
                SettingsDestination(
                    title: tr("Keyboard shortcuts"), symbol: "keyboard",
                    summary: tr("Configured: %ld", configuredShortcuts),
                    identifier: "settings-shortcuts", open: openShortcuts
                )
            }
            Card(title: tr("General")) {
                AppLanguageSetting(localizer: .shared)
                SettingToggle(title: tr("Low battery notification (below 15%)"), isOn: lowBattery) { lowBattery = $0 }
                SettingToggle(title: tr("Launch at login"), isOn: launchAtLogin) { newValue in
                    LaunchAtLogin.setEnabled(newValue)
                    launchAtLogin = LaunchAtLogin.isEnabled
                }
            }
            Button { NSApplication.shared.terminate(nil) } label: {
                Label(tr("Quit"), systemImage: "power")
            }
            .keyboardShortcut("q")
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 2)
        }
    }

    private var devicePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Device")).font(.callout).accessibilityHidden(true)
            Picker(tr("Device"), selection: Binding(
                get: { model.selectedDeviceID ?? "" }, set: { model.selectDevice($0) }
            )) {
                ForEach(model.pairedDevices, id: \.id) { Text(verbatim: $0.name).tag($0.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
        }
    }
}

/// Keep each native picker intact. Long translations stack instead of shrinking the control.
struct SettingsMenuRow<Value: Hashable>: View {
    let title: String
    let value: String
    let identifier: String
    let options: [Value]
    let label: (Value) -> String
    @Binding var selection: Value
    var shortTitle: String? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                caption.fixedSize()
                Spacer(minLength: 4)
                menu.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                caption
                menu
            }
        }
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }

    private var caption: some View {
        Text(shortTitle ?? title).font(.callout).accessibilityHidden(true)
    }

    private var menu: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { item in
                    Text(verbatim: label(item)).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: value).lineLimit(1)
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value))
        .accessibilityIdentifier(identifier)
    }
}

/// Navigation rows share a single keyboard and VoiceOver target across their entire width.
struct SettingsDestination: View {
    let title: String
    let symbol: String
    let summary: String
    let identifier: String
    let open: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 27, height: 27)
                    .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.medium))
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                    .foregroundStyle(hovered ? Theme.accent : .secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovered ? Theme.controlFill : .clear)
                    .padding(.horizontal, -5)
                    .padding(.vertical, -3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.98))
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(summary)
        .accessibilityIdentifier(identifier)
    }
}
