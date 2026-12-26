import SwiftUI

/// Says what is missing and offers the one step that fixes it.
struct OfflinePage: View {
    let model: BudsViewModel
    let openBluetoothSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if model.connection == .connecting {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else {
                Image(systemName: model.connection == .controlsUnavailable ? "headphones" : "earbuds.case")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 4) {
                Text(message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = model.lastError, model.connection == .disconnected || model.connection == .deviceNotFound {
                    Text(verbatim: error).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
            }
            actions
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var message: String {
        switch model.connection {
        case .connecting, .connected: tr("Opening the earbud controls…")
        case .controlsUnavailable: tr("Bluetooth is connected, but earbud controls are unavailable.")
        case .deviceNotFound: tr("Pair your REDMI Buds in System Settings, then reconnect.")
        case .disconnected: tr("Open the case or connect the earbuds to this Mac.")
        }
    }

    @ViewBuilder private var actions: some View {
        switch model.connection {
        case .connecting, .connected: EmptyView()
        case .controlsUnavailable:
            Button(tr("Try again"), action: model.reconnect).buttonStyle(.borderedProminent)
        case .disconnected:
            Button(tr("Reconnect"), action: model.reconnect).buttonStyle(.borderedProminent)
        case .deviceNotFound:
            HStack {
                Button(tr("Reconnect"), action: model.reconnect)
                Button(tr("Bluetooth Settings…"), action: openBluetoothSettings).buttonStyle(.borderedProminent)
            }
        }
    }
}
