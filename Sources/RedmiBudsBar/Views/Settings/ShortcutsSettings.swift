import SwiftUI

struct ShortcutsSettings: View {
    let shortcuts: GlobalShortcuts
    let powerEnabled: Bool
    let helperAvailable: Bool
    let noiseCycleSetting: NoiseShortcutCycleSetting
    var deviceShortcuts: DeviceShortcutsCard? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            if !shortcuts.isReady { Note(text: tr("Global shortcuts are unavailable."), tone: .warning) }
            RowGroup(title: tr("Noise control")) {
                editor(.noiseMode)
                RowDivider()
                noiseCycleSetting.disabled(shortcuts.recording != nil).groupRow()
            }
            if let deviceShortcuts { deviceShortcuts }
            VStack(alignment: .leading, spacing: 6) {
                RowGroup(title: tr("Bluetooth")) {
                    editor(.bluetoothOn)
                    RowDivider()
                    editor(.bluetoothOff)
                    RowDivider()
                    editor(.bluetoothToggle)
                }
                if !powerEnabled {
                    Note(text: tr("Enable Bluetooth power control in Settings to use these shortcuts."), symbol: "info.circle")
                } else if !helperAvailable {
                    Note(text: tr("Install blueutil to use Bluetooth power shortcuts."), symbol: "info.circle")
                } else {
                    Note(text: tr("Turning Bluetooth off disconnects all Bluetooth devices."), symbol: "info.circle")
                }
            }
        }
        .onDisappear { shortcuts.cancelRecording() }
    }

    private func editor(_ action: ShortcutAction) -> some View {
        ShortcutEditorRow(action: action, shortcuts: shortcuts).groupRow()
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
                    Text(action.title).fixedSize()
                    Spacer(minLength: 4)
                    controls(key, recording: recording).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(action.title)
                    controls(key, recording: recording)
                }
            }
            if let error = shortcuts.issues[action] {
                Note(text: error.message, tone: .warning).accessibilityAddTraits(.updatesFrequently)
            } else if recording {
                Note(text: tr("Use Control, Option, or Command plus a character key."))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shortcut-\(action.rawValue)")
    }

    @ViewBuilder private func controls(_ key: ShortcutKey?, recording: Bool) -> some View {
        HStack(spacing: 5) {
            if recording {
                Text(tr("Press shortcut…")).font(.callout.weight(.medium)).foregroundStyle(Theme.accent)
                    .accessibilityAddTraits(.updatesFrequently)
                Button(tr("Cancel")) { shortcuts.cancelRecording() }
                    .buttonStyle(.bordered).controlSize(.small)
            } else {
                Button { shortcuts.beginRecording(action) } label: {
                    Text(verbatim: key?.title ?? tr("Record…"))
                        .font(.callout.weight(key == nil ? .regular : .medium))
                        .foregroundStyle(key == nil ? .secondary : .primary)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 24)
                }
                .buttonStyle(QuietButtonStyle(radius: 6, fill: Theme.controlFill))
                .disabled(!shortcuts.isReady || !canRecord)
                .accessibilityLabel(tr("Set shortcut for %@", action.title))
                .accessibilityValue(key?.title ?? tr("Not set"))
                .help(tr("Set shortcut for %@", action.title))

                if key != nil {
                    IconButton(title: tr("Clear shortcut for %@", action.title), symbol: "xmark", size: 24) {
                        shortcuts.clear(action)
                    }
                }
            }
        }
    }
}
