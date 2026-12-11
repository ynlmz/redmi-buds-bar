import SwiftUI

/// A small disclosure keeps the primary shortcut editor uncluttered. Each action
/// explicitly owns its own target (they can be different or the same).
struct DeviceShortcutsCard: View {
    let menu: BluetoothDeviceMenu
    let shortcuts: GlobalShortcuts
    @State private var expanded: Bool

    init(menu: BluetoothDeviceMenu, shortcuts: GlobalShortcuts, initiallyExpanded: Bool = false) {
        self.menu = menu
        self.shortcuts = shortcuts
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        Card {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 10) {
                    let choices = DeviceShortcutChoice.all(in: menu.devices)
                    if choices.isEmpty {
                        Text(tr("Pair an audio device in Bluetooth Settings to use these shortcuts."))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    editor(.connectDevice, choices: choices)
                    Divider()
                    editor(.disconnectDevice, choices: choices)
                }.padding(.top, 7)
            } label: {
                Label(tr("Device connections"), systemImage: "headphones")
                    .font(.callout.weight(.medium))
            }
            .accessibilityIdentifier("device-connection-shortcuts")
            .onChange(of: expanded, initial: true) { _, open in
                if open { menu.refreshPairedDevices() }
                else if shortcuts.recording?.connectionIntent != nil { shortcuts.cancelRecording() }
            }
        }
    }

    private func editor(_ action: ShortcutAction, choices: [DeviceShortcutChoice]) -> some View {
        let target = menu.shortcutTargets[action]
        let current = choices.first { $0.id == target?.id }
        let title = current?.title ?? target.map { tr("%@ (unavailable)", $0.lastName) } ?? tr("Choose audio device…")
        return VStack(alignment: .leading, spacing: 4) {
            ShortcutEditorRow(action: action, shortcuts: shortcuts, canRecord: current != nil)
            Menu {
                if choices.isEmpty { Text(tr("No paired audio devices")) }
                ForEach(choices) { choice in
                    Button {
                        menu.shortcutTargets.choose(choice.row, for: action)
                    } label: {
                        if current?.id == choice.id { Label(choice.title, systemImage: "checkmark") }
                        else { Text(verbatim: choice.title) }
                    }
                }
                if target != nil {
                    Divider()
                    Button(tr("Remove device and shortcut")) {
                        shortcuts.clear(action)
                        menu.shortcutTargets.choose(nil, for: action)
                    }
                }
            } label: {
                Text(verbatim: title).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderedButton).controlSize(.small)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.caption).foregroundStyle(.secondary)
            .disabled(choices.isEmpty && target == nil)
            .accessibilityLabel(tr("Audio device for %@", action.title))
            .accessibilityValue(title)
            .help(title)
        }
    }
}
