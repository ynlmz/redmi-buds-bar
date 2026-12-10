import SwiftUI

struct BluetoothPowerSetting: View {
    @AppStorage(Blueutil.preferenceKey) private var enabled = false
    @State private var helpIsPresented = false

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Bluetooth power control")).font(.callout)
                    Text(tr("Experimental"))
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.secondary.opacity(0.12), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel(tr("Bluetooth power control (experimental)"))
            .accessibilityIdentifier("bluetooth-power-control")

            Button { helpIsPresented.toggle() } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, height: 24)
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
        .frame(maxWidth: .infinity)
    }
}

struct BluetoothPowerHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Bluetooth power control")).font(.headline)
            Text(tr("Choose Bluetooth under Menu bar icon, then right-click the Bluetooth icon to open its panel."))
            Text(tr("Power controls require blueutil to be installed. Turning Bluetooth off disconnects all Bluetooth devices."))
            Text(tr("The Bluetooth Settings link is always available."))
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(width: 266, alignment: .leading)
    }
}
