import BudsProtocol
import SwiftUI

/// Keep the shortcut summary visible without dedicating three rows to it until
/// the user wants to edit the mode selection.
struct NoiseShortcutCycleSetting: View {
    let preferences: NoiseShortcutPreferences
    /// No known model is different from a known model without noise control.
    let supportedModes: [AmbientSoundMode]?
    @State private var isExpanded: Bool

    init(preferences: NoiseShortcutPreferences, supportedModes: [AmbientSoundMode]?, initiallyExpanded: Bool = false) {
        self.preferences = preferences
        self.supportedModes = supportedModes
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        if let supportedModes {
            let available = NoiseShortcutCycle.availableModes(supported: supportedModes)
            if available.count >= 2 {
                let active = preferences.cycle.activeModes(supported: available)
                let titles = active.map(\.title)
                let valid = titles.count >= 2
                let prompt = tr("Choose available modes")
                DisclosureGroup(isExpanded: $isExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(available, id: \.self) { mode in
                            checkbox(for: mode, selected: active.contains(mode), supported: available)
                        }
                        note(tr("Keep at least two modes selected."))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 12)
                    .padding(.top, 8)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Cycle order")).font(.callout.weight(.medium))
                        note(valid ? titles.joined(separator: titles.count == 2 ? " ↔ " : " → ") : prompt)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Cycle order"))
                    .accessibilityValue(valid ? titles.joined(separator: ", ") : prompt)
                }
                .accessibilityIdentifier("noise-shortcut-cycle")
                if !valid { note(tr("The selected modes aren't available on these earbuds.")) }
            } else {
                note(tr("These earbuds don't support switching between two noise modes."))
            }
        } else {
            note(tr("Connect your earbuds to choose modes."))
        }
    }

    private func checkbox(for mode: AmbientSoundMode, selected: Bool, supported: [AmbientSoundMode]) -> some View {
        let locked = preferences.cycle.setting(mode, selected: !selected, supported: supported) == nil
        return Toggle(isOn: Binding(
            get: { preferences.cycle.selectedModes.contains(mode) },
            set: { preferences.setMode(mode, selected: $0, supportedModes: supported) }
        )) {
            Text(mode.title).font(.callout)
        }
        .toggleStyle(.checkbox)
        .controlSize(.small)
        .disabled(locked)
        .accessibilityHint(locked ? tr("Keep at least two modes selected.") : "")
        .accessibilityIdentifier("noise-cycle-mode-\(mode.rawValue)")
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
