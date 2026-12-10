import SwiftUI

/// A switch presents observed power only. Changing it yields an intent, not a new value.
struct BluetoothPanelPowerState {
    let observed: Bool?
    let available: Bool
    let powerPending: Bool
    let devicePending: Bool

    var showsSwitch: Bool { available && observed != nil }
    var canChange: Bool { showsSwitch && !powerPending && !devicePending }
}

struct BluetoothPanelPowerIntent {
    private(set) var confirmsOff = false

    /// Turning on is direct; turning off always asks separately.
    mutating func select(_ desired: Bool, state: BluetoothPanelPowerState) -> Bool? {
        guard state.canChange, !confirmsOff, let observed = state.observed, desired != observed else { return nil }
        if desired { return true }
        confirmsOff = true
        return nil
    }

    mutating func confirm(state: BluetoothPanelPowerState) -> Bool? {
        defer { confirmsOff = false }
        guard confirmsOff, state.canChange, state.observed == true else { return nil }
        return false
    }

    mutating func cancel() { confirmsOff = false }
}

struct BluetoothPanelPowerSwitch: View {
    let state: BluetoothPanelPowerState
    let confirmingOff: Bool
    let select: (Bool) -> Void

    var body: some View {
        HStack(spacing: 7) {
            if state.powerPending {
                ProgressView().controlSize(.small)
                    .accessibilityLabel(tr("Changing Bluetooth power…"))
            }
            if state.showsSwitch {
                Toggle(tr("Bluetooth power"), isOn: Binding(
                    get: { state.observed == true }, set: select))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Theme.accent)
                    .controlSize(.small)
                    .disabled(!state.canChange || confirmingOff)
                    .accessibilityLabel(tr("Bluetooth power"))
            } else if !state.powerPending {
                Image(systemName: state.observed == nil ? "circle.dotted" : "circle.fill")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(state.observed == true ? Color.green : Color.secondary)
                    .padding(.trailing, 3)
                    .accessibilityLabel(tr("Bluetooth power"))
                    .accessibilityValue(state.observed.map { $0 ? tr("On") : tr("Off") } ?? tr("Unknown"))
                    .help(state.observed.map { $0 ? tr("Bluetooth is on") : tr("Bluetooth is off") }
                          ?? tr("Bluetooth status unavailable"))
            }
        }
    }
}
