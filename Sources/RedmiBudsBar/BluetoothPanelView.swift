import SwiftUI
import BudsProtocol

struct BluetoothPanelView: View {
    let controller: BluetoothDeviceMenu
    let model: BudsViewModel
    let onHeight: (CGFloat) -> Void
    @AppStorage(Blueutil.preferenceKey) private var experimentalPower = false
    @State private var confirmOff = false

    var body: some View {
        let groups = BluetoothMenuDevice.groups(controller.devices)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Bluetooth")).font(.title3.weight(.semibold))
                Spacer()
                Label(controller.powered.map { $0 ? tr("On") : tr("Off") } ?? tr("Unknown"),
                      systemImage: "circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(controller.powered == true ? Color.green : Color.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.primary.opacity(0.06), in: Capsule())
                if controller.powerControl.target != nil {
                    ProgressView().controlSize(.small).accessibilityLabel(tr("Changing Bluetooth power…"))
                } else if experimentalPower && controller.helperAvailable, let on = controller.powered {
                    Button(on ? tr("Turn Off…") : tr("Turn On")) {
                        if on { confirmOff = true } else { controller.changePower(true) }
                    }.controlSize(.small).disabled(controller.requests.pending != nil || confirmOff)
                }
            }
            if confirmOff {
                VStack(alignment: .leading, spacing: 7) {
                    Text(tr("Turning Bluetooth off disconnects all Bluetooth devices.")).font(.caption)
                    HStack {
                        Spacer()
                        Button(tr("Cancel")) { confirmOff = false }
                        Button(tr("Turn Off"), role: .destructive) {
                            confirmOff = false
                            if controller.powered == true { controller.changePower(false) }
                        }
                    }.controlSize(.small)
                }.padding(8).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
            }
            if experimentalPower && !controller.helperAvailable {
                Text(tr("Experimental power control requires blueutil. Use Bluetooth Settings instead."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = controller.powerControl.failure {
                Text(error == .helper ? tr("Bluetooth power command failed. Use Bluetooth Settings.")
                     : tr("The Mac did not confirm the change. Check Bluetooth Settings."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let failure = controller.requests.failure {
                Text(tr("Could not change connection for %@.", failure))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    group(tr("Connected Devices"), devices: groups.connected)
                    group(tr("Paired Devices"), devices: groups.paired)
                    if controller.devices.isEmpty {
                        Text(tr("No paired devices")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                    listHeight = height
                }
            }.frame(height: min(listHeight, 305)).scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                Button { controller.showSettings() } label: {
                    Label(tr("Bluetooth Settings…"), systemImage: "gearshape")
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                Spacer()
                Button { controller.showBuds() } label: {
                    Image(systemName: "earbuds").font(.callout)
                }.buttonStyle(.plain)
                    .accessibilityLabel(tr("Open RedmiBudsBar"))
                    .help(tr("Open RedmiBudsBar"))
            }
        }
        .padding(15)
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { onHeight($0) }
        .environment(\.locale, Localizer.shared.locale)
        .onChange(of: controller.powered) { _, _ in confirmOff = false }
    }

    @State private var listHeight: CGFloat = 160

    @ViewBuilder private func group(_ title: String, devices: [BluetoothMenuDevice]) -> some View {
        if !devices.isEmpty {
            Text(title.uppercased(with: Localizer.shared.locale)).font(.caption2.weight(.semibold))
                .tracking(0.8).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(devices) { device in
                    if device.id != devices.first?.id { Divider().padding(.leading, 46) }
                    row(device)
                }
            }.background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func row(_ device: BluetoothMenuDevice) -> some View {
        let isBuds = BudsModel.isRedmiBuds(name: device.name)
        let pending = controller.requests.pending
        return HStack(spacing: 9) {
            Image(systemName: isBuds ? "earbuds" : (device.supported ? "hifispeaker" : "keyboard"))
                .font(.callout.weight(.semibold)).frame(width: 28, height: 28)
                .foregroundStyle(device.connected ? Color.accentColor : Color.secondary)
                .background(.primary.opacity(0.065), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text(detail(device)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 3)
            if pending?.id == device.id {
                ProgressView().controlSize(.small).accessibilityLabel(tr("Changing Bluetooth connection…"))
            } else if device.supported {
                Button(device.connected ? tr("Disconnect") : tr("Connect")) {
                    controller.changeConnection(.init(id: device.id, connect: !device.connected))
                }
                .controlSize(.small)
                .disabled(controller.powered != true || pending != nil || controller.powerControl.target != nil)
                .accessibilityLabel(tr("%@ %@", device.connected ? tr("Disconnect") : tr("Connect"), device.name))
            }
        }.padding(.horizontal, 9).padding(.vertical, 7)
    }

    private func detail(_ device: BluetoothMenuDevice) -> String {
        let battery = model.state.battery
        if device.connected && model.connection == .connected && device.id == model.selectedDeviceID,
           let left = battery.left?.percent, let right = battery.right?.percent {
            return tr("L %d%%  ·  R %d%%", left, right)
        }
        return device.connected ? tr("Connected") : tr("Not connected")
    }
}
