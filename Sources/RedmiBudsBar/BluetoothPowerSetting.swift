import SwiftUI

struct BluetoothPowerSetting: View {
    @AppStorage(Blueutil.preferenceKey) private var enabled = false
    @State private var helpIsPresented = false

    var body: some View {
        SettingSwitchRow(title: tr("Bluetooth power control"),
                         accessibilityTitle: tr("Bluetooth power control (experimental)"), isOn: $enabled) {
            Button { helpIsPresented.toggle() } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 21, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("About Bluetooth power control"))
            .accessibilityIdentifier("bluetooth-power-control-info")
            .help(tr("About Bluetooth power control"))
            .popover(isPresented: $helpIsPresented, arrowEdge: .trailing) {
                BluetoothPowerHelp()
            }
        }
        .accessibilityIdentifier("bluetooth-power-control-row")
    }
}

struct BluetoothPowerHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Bluetooth power control (experimental)")).font(.headline)
            Text(tr("Use keyboard shortcuts to control Bluetooth, or choose the Bluetooth menu bar icon and right-click it to open its panel."))
            Text(tr("Power controls require blueutil to be installed. Turning Bluetooth off disconnects all Bluetooth devices."))
            Text(tr("The Bluetooth Settings link is always available."))
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(width: 266, alignment: .leading)
    }
}
