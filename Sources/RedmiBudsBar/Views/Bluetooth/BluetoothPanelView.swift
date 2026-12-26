import SwiftUI
import BudsProtocol

struct BluetoothPanelView: View {
    let controller: BluetoothDeviceMenu
    let model: BudsViewModel
    let onHeight: (CGFloat) -> Void
    @AppStorage(Blueutil.preferenceKey) private var experimentalPower = false

    var body: some View {
        let devices = BluetoothMenuDevice.menuOrder(controller.devices)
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
                VStack(alignment: .leading, spacing: 0) {
                    if devices.isEmpty {
                        Text(tr("No paired devices")).font(.callout).foregroundStyle(.secondary)
                    } else {
                        ForEach(devices) { device in
                            row(device)
                        }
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
            .buttonStyle(BluetoothRowStyle())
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
              let left = model.state.battery.left?.percent,
              let right = model.state.battery.right?.percent else { return nil }
        return BluetoothPanelBattery(left: left, right: right)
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
                .font(.callout.weight(.semibold))
                .foregroundStyle(device.connected ? Color.accentColor : Color.secondary)
                .frame(width: 30, height: 30)
                .background {
                    if device.connected {
                        Circle().fill(Color.accentColor.opacity(0.12))
                        Circle().strokeBorder(Color.accentColor, lineWidth: 1.5)
                    }
                }
                .accessibilityHidden(true)
            Text(device.name)
                .font(.callout.weight(device.connected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(device.name)
            Spacer(minLength: 4)
            if changing {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else if let battery {
                Label(battery.label, systemImage: battery.symbol)
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct BluetoothRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if enabled && (hovered || configuration.isPressed) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.primary.opacity(configuration.isPressed ? 0.13 : 0.07))
                }
            }
            .onHover { hovered = $0 }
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
