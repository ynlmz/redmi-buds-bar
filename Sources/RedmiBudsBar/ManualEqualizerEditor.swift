import BudsProtocol
import SwiftUI

struct ManualEqualizerEditor: View {
    let title: String
    let session: EqualizerEditingSession
    let applying: Bool
    let failed: Bool
    let changeGain: (Int, Int) -> Void
    let reset: () -> Void
    let retry: () -> Void
    let back: () -> Void
    let suggestedName: String
    let save: (String) -> String?
    @State private var naming = false
    @State private var name = ""
    @State private var nameError: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label { Text(verbatim: title).lineLimit(2) } icon: {
                    Image(systemName: "slider.vertical.3").foregroundStyle(Theme.accent)
                }
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(tr("Back"), action: back)
            }

            status

            EqualizerGainChart(curve: session.curve)
                .padding(6)
                .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8))

            Grid(horizontalSpacing: 14, verticalSpacing: 3) {
                ForEach(0..<(EqualizerCurve.bandFrequencies.count / 2), id: \.self) { row in
                    GridRow {
                        bandControl(index: row * 2)
                        bandControl(index: row * 2 + 1)
                    }
                }
            }
            .controlSize(.mini)

            Divider()

            if naming {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        TextField(tr("Preset name"), text: $name)
                            .textFieldStyle(.roundedBorder)
                            .focused($nameFocused)
                            .onSubmit(saveName)
                        Button(tr("Cancel")) {
                            naming = false
                            nameError = nil
                        }
                        Button(tr("Save"), action: saveName)
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let nameError {
                        Label(nameError, systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack {
                    Button(tr("Reset"), action: reset)
                        .help(tr("Restore the original EQ"))
                        .disabled(!session.canReset)
                    Spacer()
                    Button(tr("Save as preset…")) {
                        name = suggestedName
                        nameError = nil
                        naming = true
                    }
                }
            }
        }
        .controlSize(.small)
        .onChange(of: naming) { _, value in nameFocused = value }
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            if !session.isLive {
                Label(tr("Editing a copy · Earbuds unchanged"), systemImage: "square.on.square")
            } else if session.requestedTarget != nil && applying {
                ProgressView().controlSize(.mini).accessibilityHidden(true)
                Text(tr("Updating earbuds…")).accessibilityAddTraits(.updatesFrequently)
            } else if session.requestedTarget != nil && failed {
                Label(tr("Earbuds didn’t confirm the equalizer change."), systemImage: "exclamationmark.circle")
                Spacer(minLength: 0)
                Button(tr("Retry"), action: retry)
            } else if session.requestedTarget != nil {
                Label(tr("Active on earbuds"), systemImage: "checkmark.circle")
            } else if case .firmware = session.original {
                Text(tr("Sliders start flat. Edits apply live."))
            } else {
                Text(tr("Edits apply live."))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(minHeight: 17, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func saveName() {
        guard naming else { return }
        nameError = save(name)
        if nameError == nil { naming = false }
    }

    private func bandControl(index: Int) -> some View {
        let frequency = EqualizerCurve.bandFrequencies[index]
        let gain = session.curve.gains[index]
        let frequencyLabel: String = if frequency >= 1000 && frequency.isMultiple(of: 1000) {
            tr("%d kHz", frequency / 1000)
        } else {
            tr("%d Hz", frequency)
        }
        let gainLabel = gain > 0 ? "+\(gain)" : "\(gain)"
        let range = EqualizerCurve.gainRange
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(frequencyLabel)
                Spacer()
                Text(tr("%@ dB", gainLabel)).foregroundStyle(.secondary)
            }
            .font(.caption2.monospacedDigit())
            .accessibilityHidden(true)
            Slider(value: Binding(
                get: { Double(gain) },
                set: { changeGain(index, Int($0.rounded())) }
            ), in: Double(range.lowerBound)...Double(range.upperBound), step: 1) {
                Text(frequencyLabel)
            }
            .labelsHidden()
            .tint(Theme.accent)
            .accessibilityValue(Text(tr("%@ dB", gainLabel)))
        }
        .frame(maxWidth: .infinity)
    }
}
