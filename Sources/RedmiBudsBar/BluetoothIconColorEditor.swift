import AppKit
import SwiftUI

/// Presets take one click. The precise editor is part of the same panel.
struct BluetoothIconColorEditor: View {
    let state: BluetoothIconState
    let store: BluetoothIconAppearanceStore
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var draft: BluetoothIconColorDraft
    @State private var isExpanded: Bool

    init(state: BluetoothIconState, store: BluetoothIconAppearanceStore, startingRGB: BluetoothIconRGB,
         initiallyExpanded: Bool = false, done: @escaping () -> Void) {
        self.state = state
        self.store = store
        self.done = done
        _draft = State(initialValue: BluetoothIconColorDraft(rgb: startingRGB))
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        let stored = store.value.look(for: state)
        let shown = store.displayedLook(for: state)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(tr("Preset colors")).font(.caption.weight(.semibold))
                Spacer(minLength: 4)
                Button(tr("Reset color"), action: reset)
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(stored.ink == BluetoothIconLooks.colorful[state].ink && stored.customColor == nil)
                    .accessibilityIdentifier("bluetooth-color-reset")
            }
            HStack(spacing: 4) {
                ForEach(BluetoothIconPaletteColor.allCases, id: \.self) { color in
                    let option = BluetoothIconInk.palette(color)
                    Button { choose(option) } label: {
                        BluetoothInkSwatch(ink: option, selected: shown.ink == option)
                            .frame(minWidth: 25, minHeight: 25).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(color.title)
                    .accessibilityLabel(color.title)
                    .accessibilityAddTraits(shown.ink == option ? .isSelected : [])
                    .accessibilityIdentifier("bluetooth-color-preset-\(color.rawValue)")
                }
            }
            if isExpanded {
                customTile(stored: stored, shown: shown)
                expandedControls(stored: stored)
            } else {
                HStack(spacing: 8) {
                    customTile(stored: stored, shown: shown)
                    doneButton(tr("Done"), action: done)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bluetooth-color-editor")
        .onChange(of: store.hasColorPreview(for: state)) { wasPreviewing, isPreviewing in
            // If the panel closes during a drag, restore the last persisted color on return.
            guard wasPreviewing, !isPreviewing, isExpanded else { return }
            let rgb = savedColor(store.value.look(for: state))
            if draft.rgb != rgb { draft = BluetoothIconColorDraft(rgb: rgb) }
        }
        .onDisappear { store.cancelColorPreview(for: state) }
    }

    private func customTile(stored: BluetoothIconLook, shown: BluetoothIconLook) -> some View {
        let rgb = shown.customColor
        let title = tr(isExpanded ? "Custom color" : "Custom color…")
        return Button { togglePlane(stored) } label: {
            HStack(spacing: 7) {
                if let rgb {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(nsColor: rgb.nsColor))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.7))
                        .frame(width: 17, height: 15).accessibilityHidden(true)
                } else {
                    Image(systemName: "eyedropper")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 17).accessibilityHidden(true)
                }
                Text(title).font(.caption.weight(.medium))
                Spacer(minLength: 4)
                Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 8).frame(minHeight: 24)
            .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(rgb?.hex ?? "")
        .accessibilityAddTraits(shown.ink.isCustom ? .isSelected : [])
        .accessibilityIdentifier("bluetooth-color-custom")
    }

    private func expandedControls(stored: BluetoothIconLook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            BluetoothIconColorPlane(point: draft.point, rgb: draft.rgb) { next, finished in
                let previous = draft.rgb
                let selected = draft.move(to: next)
                if selected != previous { store.previewColor(selected, for: state) }
                if finished { store.commitColorPreview(for: state) }
            }
            HStack(spacing: 7) {
                Text(tr("Hex")).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(tr("Hex color"), text: Binding(get: { draft.hex }, set: typeHex), prompt: Text("#34C759"))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .controlSize(.small)
                    .frame(maxWidth: 101)
                    .accessibilityIdentifier("bluetooth-color-hex")
                    .accessibilityHint(tr("Enter six hexadecimal digits, such as #34C759."))
                    .onSubmit { if draft.isValidHex { finish(stored) } }
                Spacer(minLength: 4)
                doneButton(tr(needsExplicitApply(stored) ? "Use color" : "Done"), disabled: !draft.isValidHex) {
                    finish(stored)
                }
            }
            if !draft.isValidHex {
                Text(tr("Enter six hexadecimal digits, such as #34C759."))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    private func doneButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(disabled)
            .accessibilityIdentifier("bluetooth-color-done")
    }

    private func needsExplicitApply(_ stored: BluetoothIconLook) -> Bool {
        stored.customColor != nil && !stored.ink.isCustom
    }

    private func finish(_ stored: BluetoothIconLook) {
        if needsExplicitApply(stored) { store.setInk(.rgb(draft.rgb), for: state) }
        done()
    }

    private func choose(_ ink: BluetoothIconInk) {
        store.setInk(ink, for: state)
        isExpanded = false
    }

    private func reset() {
        store.resetInk(for: state)
        isExpanded = false
    }

    private func togglePlane(_ stored: BluetoothIconLook) {
        if isExpanded { store.cancelColorPreview(for: state) }
        else { draft = BluetoothIconColorDraft(rgb: savedColor(stored)) }
        isExpanded.toggle()
    }

    private func savedColor(_ look: BluetoothIconLook) -> BluetoothIconRGB {
        look.customColor ?? Self.readRGB(look.ink, scheme: scheme)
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

private extension BluetoothIconInk {
    var isCustom: Bool {
        if case .rgb = self { return true }
        return false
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
