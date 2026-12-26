import SwiftUI
import BudsProtocol

struct BluetoothPanelView: View {
    let controller: BluetoothDeviceMenu
    let model: BudsViewModel
    let onHeight: (CGFloat) -> Void
    @AppStorage(Blueutil.preferenceKey) private var experimentalPower = false

    var body: some View {
        let devices = BluetoothMenuDevice.groups(controller.devices)
        let helperAvailable = experimentalPower && controller.helperAvailable
        let powerState = BluetoothPanelPowerState(observed: controller.powered, optedIn: experimentalPower, helperAvailable: helperAvailable,
            powerPending: controller.powerControl.target != nil, devicePending: controller.requests.pending != nil)
        BluetoothPanelChrome(onHeight: onHeight) {
            HStack {
                Text(tr("Bluetooth")).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                BluetoothPanelPowerSwitch(state: powerState) { desired in
                    if let requested = powerState.request(for: desired) { controller.changePower(requested) }
                }
            }
            if experimentalPower && !helperAvailable {
                Note(text: tr("Experimental power control requires blueutil. Use Bluetooth Settings instead."), symbol: "info.circle")
            }
            if let error = controller.powerControl.failure {
                Note(text: error == .helper ? tr("Bluetooth power command failed. Use Bluetooth Settings.")
                     : tr("The Mac did not confirm the change. Check Bluetooth Settings."), tone: .warning)
            }
            if let failure = controller.requests.failure {
                Note(text: tr("Could not change connection for %@.", failure), tone: .warning)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if controller.devices.isEmpty {
                        Text(tr("No paired devices")).foregroundStyle(.secondary).padding(.horizontal, 8)
                    }
                    section(tr("Connected Devices"), devices.connected)
                    section(tr("Paired Devices"), devices.paired)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                    listHeight = height
                }
            }
            .frame(height: min(listHeight, 330))
            .scrollBounceBehavior(.basedOnSize)
            .padding(.horizontal, -8)
            Divider()
            VStack(spacing: 0) {
                footerRow(tr("Bluetooth Settings…"), symbol: "gearshape", action: controller.showSettings)
                footerRow(tr("Open RedmiBudsBar"), symbol: "earbuds", action: controller.showBuds)
            }
            .padding(.horizontal, -8)
            .padding(.vertical, -4)
        }
        .environment(\.locale, Localizer.shared.locale)
    }

    @State private var listHeight: CGFloat = 160

    @ViewBuilder private func section(_ title: String, _ devices: [BluetoothMenuDevice]) -> some View {
        if !devices.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title).padding(.horizontal, 8)
                VStack(spacing: 0) { ForEach(devices) { row($0) } }
            }
        }
    }

    private func footerRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 28).accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
        }
        .buttonStyle(QuietButtonStyle(radius: 8))
    }

    @ViewBuilder private func row(_ device: BluetoothMenuDevice) -> some View {
        let changing = controller.requests.pending?.id == device.id
        let battery = batteryPresentation(device)
        let value = [device.kind.title,
                     changing ? tr("Changing Bluetooth connection…") : (device.connected ? tr("Connected") : tr("Not connected")),
                     battery?.label].compactMap { $0 }.joined(separator: ", ")
        if device.supported {
            Button {
                controller.toggleMenuDevice(id: device.id)
            } label: {
                BluetoothPanelDeviceRow(device: device, changing: changing, battery: battery)
            }
            .buttonStyle(QuietButtonStyle(radius: 8))
            .disabled(!controller.canToggleMenuDevice(id: device.id))
            .accessibilityLabel(Text(device.name))
            .accessibilityValue(Text(value))
            .accessibilityHint(Text(device.connected ? tr("Disconnect") : tr("Connect")))
        } else {
            BluetoothPanelDeviceRow(device: device, changing: changing, battery: battery)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(device.name))
                .accessibilityValue(Text(value))
        }
    }

    private func batteryPresentation(_ device: BluetoothMenuDevice) -> BluetoothPanelBattery? {
        guard device.connected, model.connection == .connected, device.id == model.selectedDeviceID,
              let lowest = model.state.battery.lowestEarbudPercent else { return nil }
        // One earbud can stay in the case and report nothing. Show the one that does.
        return BluetoothPanelBattery(left: model.state.battery.left?.percent ?? lowest,
                                     right: model.state.battery.right?.percent ?? lowest)
    }
}

struct BluetoothPanelBattery {
    let left: Int
    let right: Int

    var label: String { left == right ? "\(left)%" : tr("L %d%%  ·  R %d%%", left, right) }

    var symbol: String {
        switch min(left, right) {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

struct BluetoothPanelDeviceRow: View {
    let device: BluetoothMenuDevice
    let changing: Bool
    let battery: BluetoothPanelBattery?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.kind.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(device.connected ? Theme.onSelection : .primary)
                .frame(width: 28, height: 28)
                .background(device.connected ? Theme.selection : Theme.controlFill, in: Circle())
                .accessibilityHidden(true)
            Text(device.name)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(device.name)
            Spacer(minLength: 4)
            if changing {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else if let battery {
                Label(battery.label, systemImage: battery.symbol)
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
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
