import SwiftUI

/// The first page names the earbuds. Every other page names itself and offers the way back.
struct PanelHeader: View {
    let model: BudsViewModel
    let page: PanelPage
    var title: String?
    let navigate: (PanelPage) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let parent = page.parent {
                IconButton(title: tr("Back"), symbol: "chevron.backward") { navigate(parent) }
                    .keyboardShortcut("[")
                    .padding(.leading, -6)
                Text(verbatim: title ?? page.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: model.deviceName)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    ConnectionStatus(model: model)
                }
                Spacer(minLength: 0)
                if model.connection == .connected { RefreshButton(refresh: model.refresh) }
                IconButton(title: tr("Settings"), symbol: "gearshape") { navigate(.settings) }
                    .keyboardShortcut(",")
                    .padding(.trailing, -4)
            }
        }
        .frame(minHeight: 34)
    }
}

private struct ConnectionStatus: View {
    let model: BudsViewModel

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private var color: Color {
        switch model.connection {
        case .connected: .green
        case .connecting, .controlsUnavailable: .orange
        case .disconnected, .deviceNotFound: Color(nsColor: .tertiaryLabelColor)
        }
    }

    private var text: String {
        switch model.connection {
        case .connected:
            model.state.bothEarbudsInCase(for: model.budsModel.id) ? tr("Earbuds are in the case") : tr("Connected")
        case .connecting: tr("Connecting...")
        case .controlsUnavailable: tr("Controls unavailable")
        case .disconnected: tr("Disconnected")
        case .deviceNotFound: tr("No earbuds paired")
        }
    }
}

/// One turn of the arrow acknowledges the press; the refreshed values are the actual result.
private struct RefreshButton: View {
    let refresh: () -> Void
    @State private var turns = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            refresh()
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.5)) { turns += 1 } }
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(turns * 360))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(QuietButtonStyle())
        .keyboardShortcut("r")
        .accessibilityLabel(tr("Refresh"))
        .help(tr("Refresh"))
    }
}

private extension PanelPage {
    var title: String {
        switch self {
        case .controls: tr("Controls")
        case .equalizer, .equalizerEditor: tr("Equalizer")
        case .gestures: tr("Gestures")
        case .find: tr("Find my earbuds")
        case .settings: tr("Settings")
        case .shortcuts: tr("Keyboard shortcuts")
        case .appearance: tr("Bluetooth icon appearance")
        }
    }
}
