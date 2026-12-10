import SwiftUI

/// A switch presents observed power only. Changing it yields an intent, not a new value.
struct BluetoothPanelPowerState {
    let observed: Bool?
    enum Presentation: Equatable {
        case label(Bool?)
        case toggle
        case indicator
    }

    let optedIn: Bool
    let helperAvailable: Bool
    let powerPending: Bool
    let devicePending: Bool

    var presentation: Presentation {
        if !optedIn { return .label(observed) }
        return helperAvailable && observed != nil ? .toggle : .indicator
    }

    var showsSwitch: Bool { presentation == .toggle }
    var canChange: Bool { showsSwitch && !powerPending && !devicePending }
    func request(for desired: Bool) -> Bool? {
        guard canChange, let observed, desired != observed else { return nil }
        return desired
    }
}

struct BluetoothPanelPowerSwitch: View {
    let state: BluetoothPanelPowerState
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
                    .disabled(!state.canChange)
                    .accessibilityLabel(tr("Bluetooth power"))
            } else if case .label(let observed) = state.presentation {
                Text(observed.map { $0 ? tr("On") : tr("Off") } ?? tr("Unavailable"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityLabel(tr("Bluetooth power"))
                    .accessibilityValue(observed.map { $0 ? tr("On") : tr("Off") } ?? tr("Unavailable"))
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
