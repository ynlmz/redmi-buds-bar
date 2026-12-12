import SwiftUI
import BudsProtocol

struct BluetoothPanelView: View {
    let controller: BluetoothDeviceMenu
    let model: BudsViewModel
    let onHeight: (CGFloat) -> Void
    @AppStorage(Blueutil.preferenceKey) private var experimentalPower = false

    var body: some View {
        let groups = BluetoothMenuDevice.groups(controller.devices)
        let helperAvailable = experimentalPower && controller.helperAvailable
        let powerState = BluetoothPanelPowerState(observed: controller.powered, optedIn: experimentalPower, helperAvailable: helperAvailable,
            powerPending: controller.powerControl.target != nil, devicePending: controller.requests.pending != nil)
        BluetoothPanelChrome(onHeight: onHeight) {
            HStack {
                Text(tr("Bluetooth")).font(.title3.weight(.semibold))
                Spacer()
                BluetoothPanelPowerSwitch(state: powerState) { desired in
                    if let requested = powerState.request(for: desired) { controller.changePower(requested) }
                }
            }
            if experimentalPower && !helperAvailable {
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
        .environment(\.locale, Localizer.shared.locale)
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
            } else if let action = controller.action(for: device) {
                switch action {
                case .checking:
                    ProgressView().controlSize(.small).accessibilityLabel(tr("Checking %@…", device.name))
                case .check:
                    Button(tr("Check")) { controller.checkAvailability(id: device.id) }
                        .controlSize(.small)
                        .disabled(controller.availability.checking || pending != nil)
                        .help(tr("Check whether this device responds without connecting."))
                        .accessibilityLabel(tr("Check availability of %@", device.name))
                case .connect, .disconnect:
                    let title = action == .connect ? tr("Connect") : tr("Disconnect")
                    Button(title) {
                        controller.changeConnection(.init(id: device.id, connect: action == .connect))
                    }
                    .controlSize(.small)
                    .disabled(controller.powered != true || pending != nil || controller.powerControl.target != nil)
                    .accessibilityLabel(tr("%@ %@", title, device.name))
                }
            }
        }.padding(.horizontal, 9).padding(.vertical, 7)
    }

    private func detail(_ device: BluetoothMenuDevice) -> String {
        let battery = model.state.battery
        if device.connected && model.connection == .connected && device.id == model.selectedDeviceID,
           let left = battery.left?.percent, let right = battery.right?.percent {
            return tr("L %d%%  ·  R %d%%", left, right)
        }
        if device.connected { return tr("Connected") }
        switch controller.availability.status(device.id) {
        case .unknown: return tr("Not connected")
        case .checking: return tr("Checking availability…")
        case .unconfirmed: return tr("No response confirmed")
        case .responded: return tr("Just responded")
        }
    }
}


/// Read the ideal content height inside the scroll viewport, independent of the
/// host's current size. The footer stays reachable even on very short screens.
struct BluetoothPanelChrome<Content: View>: View {
    static var topInset: CGFloat { 12 }
    let onHeight: (CGFloat) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView { sizedContent }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.top)
    }

    var sizedContent: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(.top, Self.topInset)
            .padding([.horizontal, .bottom], 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { onHeight($0) }
    }
}
