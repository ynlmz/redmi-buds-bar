import AppKit
import SwiftUI

/// A single, in-panel editor. No modal handoff or second AppKit window is needed.
struct BluetoothIconColorEditor: View {
    let state: BluetoothIconState
    let store: BluetoothIconAppearanceStore
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var draft: BluetoothIconColorDraft

    init(state: BluetoothIconState, store: BluetoothIconAppearanceStore, startingRGB: BluetoothIconRGB,
         done: @escaping () -> Void) {
        self.state = state
        self.store = store
        self.done = done
        _draft = State(initialValue: BluetoothIconColorDraft(rgb: startingRGB))
    }

    var body: some View {
        let ink = store.value.look(for: state).ink
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(tr("Custom color")).font(.caption.weight(.semibold))
                Spacer(minLength: 4)
                Button(tr("Reset color")) { choose(BluetoothIconLooks.colorful[state].ink) }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(ink == BluetoothIconLooks.colorful[state].ink)
                    .accessibilityIdentifier("bluetooth-color-reset")
            }
            HStack(spacing: 4) {
                ForEach(BluetoothIconPaletteColor.allCases, id: \.self) { color in
                    let option = BluetoothIconInk.palette(color)
                    Button { choose(option) } label: {
                        BluetoothInkSwatch(ink: option, selected: ink == option)
                            .frame(minWidth: 25, minHeight: 25).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(color.title)
                    .accessibilityLabel(color.title)
                    .accessibilityAddTraits(ink == option ? .isSelected : [])
                    .accessibilityIdentifier("bluetooth-color-preset-\(color.rawValue)")
                }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                slider(.hue, title: tr("Hue"))
                slider(.saturation, title: tr("Saturation"))
                slider(.brightness, title: tr("Brightness"))
            }
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(ink.isTemplate ? Color.primary : Color(nsColor: ink.nsColor))
                    .frame(width: 17, height: 17).accessibilityHidden(true)
                TextField(tr("Hex color"), text: Binding(get: { draft.hex }, set: typeHex), prompt: Text("#34C759"))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .controlSize(.small)
                    .frame(maxWidth: 101)
                    .accessibilityIdentifier("bluetooth-color-hex")
                    .accessibilityHint(tr("Enter six hexadecimal digits, such as #34C759."))
                    .onSubmit { if draft.isValidHex { done() } }
                Spacer(minLength: 4)
                Button(tr("Done"), action: done)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!draft.isValidHex)
                    .accessibilityIdentifier("bluetooth-color-done")
            }
            if !draft.isValidHex {
                Text(tr("Enter six hexadecimal digits, such as #34C759."))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bluetooth-color-editor")
    }

    private func slider(_ channel: BluetoothIconColorDraft.Channel, title: String) -> some View {
        GridRow {
            Text(title).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { draft.value(for: channel) }, set: { newValue in
                if let rgb = draft.adjust(channel, to: newValue) { store.setInk(.rgb(rgb), for: state) }
            }), in: 0...1) {
                Text(title)
            }
            .labelsHidden().controlSize(.small)
            .accessibilityLabel(title)
        }
    }

    private func choose(_ ink: BluetoothIconInk) {
        store.setInk(ink, for: state)
        draft = BluetoothIconColorDraft(rgb: Self.readRGB(ink, scheme: scheme))
    }

    private func typeHex(_ text: String) {
        if let rgb = draft.typeHex(text) { store.setInk(.rgb(rgb), for: state) }
    }

    static func readRGB(_ ink: BluetoothIconInk, scheme: ColorScheme) -> BluetoothIconRGB {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        var rgb: BluetoothIconRGB?
        appearance?.performAsCurrentDrawingAppearance { rgb = BluetoothIconRGB(color: ink.nsColor) }
        return rgb ?? BluetoothIconRGB(color: ink.nsColor) ?? .init(red: 0, green: 0, blue: 0)
    }
}

struct BluetoothInkSwatch: View {
    let ink: BluetoothIconInk
    let selected: Bool

    var body: some View {
        ZStack {
            Circle().fill(ink.isTemplate ? Color.primary : Color(nsColor: ink.nsColor))
                .frame(width: 13, height: 13)
            Circle().strokeBorder(selected ? Theme.accent : Color.secondary.opacity(0.35),
                                  lineWidth: selected ? 1.5 : 0.75)
                .frame(width: 19, height: 19)
        }
    }
}
