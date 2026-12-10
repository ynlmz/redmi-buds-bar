import SwiftUI

/// The recorder has three distinct states: unassigned, assigned, and listening.
struct NoiseModeShortcutSetting: View {
    let shortcut: NoiseModeShortcut

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "keyboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26, height: 26)
                    .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Global noise mode shortcut"))
                        .font(.callout.weight(.semibold))
                    Text(tr("Switch between Noise Cancelling and Transparency."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            if shortcut.isRecording {
                HStack(spacing: 8) {
                    Label(tr("Press shortcut…"), systemImage: "keyboard")
                        .foregroundStyle(Theme.accent)
                        .font(.callout.weight(.medium))
                        .accessibilityAddTraits(.updatesFrequently)
                    Spacer(minLength: 4)
                    Button(tr("Cancel")) { shortcut.cancelRecording() }
                }

                Text(tr("Use Control, Option, or Command plus a character key."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    if let title = shortcut.shortcutTitle {
                        keycaps(for: title)
                    } else {
                        Text(tr("Not set"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    if shortcut.shortcutTitle != nil {
                        Button(tr("Clear")) { shortcut.clear() }
                            .accessibilityLabel(tr("Clear noise mode shortcut"))
                        Button(tr("Change…")) { shortcut.beginRecording() }
                            .accessibilityLabel(tr("Change noise mode shortcut"))
                    } else {
                        Button(tr("Record shortcut")) { shortcut.beginRecording() }
                    }
                }
            }

            if let error = shortcut.error,
               !shortcut.isRecording || error != "Use Control, Option, or Command plus a character key." {
                Label(tr(error), systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(10)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            if shortcut.isRecording {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDisappear { shortcut.cancelRecording() }
    }

    private func keycaps(for title: String) -> some View {
        // Split only the leading modifier glyphs; a character key may render as multiple glyphs.
        let modifiers = title.dropLast().prefix { "⌃⌥⇧⌘".contains($0) }
        let keys = modifiers.map(String.init) + [String(title.dropFirst(modifiers.count))]
        return HStack(spacing: 3) {
            ForEach(keys.indices, id: \.self) { index in
                Text(verbatim: keys[index])
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .padding(.horizontal, 4)
                    .frame(minWidth: 18, minHeight: 21)
                    .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 4))
                    .overlay {
                        RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.13))
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Current noise mode shortcut"))
        .accessibilityValue(Text(verbatim: title))
    }
}
