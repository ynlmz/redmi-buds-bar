import SwiftUI

/// Keep the main settings compact. The whole row, including its label, opens the editor.
struct ShortcutsSettingsLink: View {
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: "keyboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26, height: 26)
                    .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text(tr("Keyboard shortcuts")).font(.callout.weight(.medium))
                Spacer()
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary).accessibilityHidden(true)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings-shortcuts")
    }
}

struct ShortcutsSettings: View {
    let shortcuts: GlobalShortcuts
    let powerEnabled: Bool
    let helperAvailable: Bool
    let noiseCycleSetting: NoiseShortcutCycleSetting
    var deviceShortcuts: DeviceShortcutsCard? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Keyboard shortcuts")).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(tr("Select an action and record a key combination."))
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 2)
            Card(title: tr("Bluetooth")) {
                editor(.bluetoothOn)
                Divider()
                editor(.bluetoothOff)
                Divider()
                editor(.bluetoothToggle)
                if !powerEnabled || !helperAvailable {
                    note(!powerEnabled ? tr("Enable Bluetooth power control in Settings to use these shortcuts.")
                         : tr("Install blueutil to use Bluetooth power shortcuts."), icon: "info.circle")
                }
                note(tr("Turning Bluetooth off disconnects all Bluetooth devices."), icon: "power")
            }
            Card(title: tr("Noise control")) {
                editor(.noiseMode)
                noiseCycleSetting.disabled(shortcuts.recording != nil)
            }
            if let deviceShortcuts { deviceShortcuts }
            if !shortcuts.isReady { note(tr("Global shortcuts are unavailable."), icon: "exclamationmark.circle") }
        }
        .onDisappear { shortcuts.cancelRecording() }
    }

    private func note(_ text: String, icon: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).accessibilityHidden(true)
        }.font(.caption).foregroundStyle(.secondary)
    }

    private func editor(_ action: ShortcutAction) -> some View {
        ShortcutEditorRow(action: action, shortcuts: shortcuts)
    }
}

struct ShortcutEditorRow: View {
    let action: ShortcutAction
    let shortcuts: GlobalShortcuts
    var canRecord = true

    var body: some View {
        let recording = shortcuts.recording == action
        let key = shortcuts.key(for: action)
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(action.title).font(.callout.weight(.medium)).fixedSize()
                    Spacer(minLength: 4)
                    controls(key, recording: recording).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(action.title).font(.callout.weight(.medium))
                    controls(key, recording: recording)
                }
            }
            if let error = shortcuts.issues[action] {
                Text(error.message).font(.caption)
                    .accessibilityAddTraits(.updatesFrequently)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            } else if recording {
                Text(tr("Use Control, Option, or Command plus a character key."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shortcut-\(action.rawValue)")
    }

    @ViewBuilder private func controls(_ key: ShortcutKey?, recording: Bool) -> some View {
        HStack(spacing: 5) {
            if recording {
                Text(tr("Press shortcut…")).font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                    .accessibilityAddTraits(.updatesFrequently)
                Button(tr("Cancel")) { shortcuts.cancelRecording() }
                    .buttonStyle(.bordered).controlSize(.small)
            } else {
                Button { shortcuts.beginRecording(action) } label: {
                    HStack(spacing: 4) {
                        if let key {
                            Text(verbatim: key.title)
                                .font(.system(.callout, design: .monospaced).weight(.semibold))
                        } else {
                            Text(tr("Record…")).font(.caption.weight(.medium))
                        }
                    }
                    .padding(.horizontal, 8).frame(minHeight: 23)
                    .foregroundStyle(key == nil ? Theme.accent : Color.primary)
                    .background(key == nil ? Theme.selectedFill : Theme.controlFill, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .disabled(!shortcuts.isReady || !canRecord)
                .accessibilityLabel(tr("Set shortcut for %@", action.title))
                .accessibilityValue(key?.title ?? tr("Not set"))
                .help(tr("Set shortcut for %@", action.title))

                if key != nil {
                    Button { shortcuts.clear(action) } label: {
                        Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary).frame(width: 20, height: 23)
                    }
                    .buttonStyle(.plain)
                    .help(tr("Clear shortcut for %@", action.title))
                    .accessibilityLabel(tr("Clear shortcut for %@", action.title))
                }
            }
        }
    }
}
