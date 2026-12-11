import BudsProtocol
import SwiftUI

/// A compact native chooser for the two modes the existing hotkey toggles.
struct NoiseShortcutPairSetting: View {
    let preferences: NoiseShortcutPreferences
    /// No known model is different from a known model without noise control.
    let supportedModes: [AmbientSoundMode]?

    var body: some View {
        let modes = supportedModes ?? []
        let options = NoiseShortcutPair.available(for: modes)
        if options.isEmpty {
            note(supportedModes == nil ? tr("Connect your earbuds to choose modes.")
                 : tr("These earbuds don't support switching between two noise modes."))
        } else {
            let selected = options.contains(preferences.pair) ? preferences.pair : nil
            let display = selected?.title ?? tr("Choose modes…")
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Between"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Menu {
                    Picker(tr("Noise mode pair"), selection: Binding(
                        get: { options.contains(preferences.pair) ? preferences.pair : nil },
                        set: { if let pair = $0 { preferences.select(pair, supportedModes: modes) } }
                    )) {
                        if selected == nil {
                            Text(tr("Choose modes…")).tag(nil as NoiseShortcutPair?).disabled(true)
                        }
                        ForEach(options, id: \.self) { pair in
                            Text(pair.title).tag(Optional(pair))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.inline)
                } label: {
                    Text(display)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .accessibilityLabel(tr("Noise mode pair"))
                .accessibilityValue(selected?.accessibleTitle ?? display)
                .accessibilityIdentifier("noise-shortcut-pair")

                if selected == nil { note(tr("The selected modes aren't available on these earbuds.")) }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension NoiseShortcutPair {
    var title: String { "\(first.title) ↔ \(second.title)" }
    var accessibleTitle: String { tr("%@ and %@", first.title, second.title) }
}
