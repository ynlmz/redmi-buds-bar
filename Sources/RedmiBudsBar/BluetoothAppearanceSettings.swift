import AppKit
import SwiftUI

/// Device-independent previews and preferences for the Bluetooth status item.
struct BluetoothAppearanceSettings: View {
    let store: BluetoothIconAppearanceStore
    let batteryStyle: MenuBarBatteryStyle
    @Environment(\.colorScheme) private var scheme
    @State private var editingState: BluetoothIconState?
    private let initiallyShowsPlane: Bool

    init(store: BluetoothIconAppearanceStore, batteryStyle: MenuBarBatteryStyle,
         initiallyEditing: BluetoothIconState? = nil, initiallyShowsPlane: Bool = false) {
        self.store = store
        self.batteryStyle = batteryStyle
        self.initiallyShowsPlane = initiallyShowsPlane
        _editingState = State(initialValue: initiallyEditing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("Bluetooth icon appearance")).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(tr("Changes appear in the menu bar as you make them."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.horizontal, 2)

            Card(title: tr("Live preview")) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(BluetoothIconState.allCases) { state in
                        BluetoothIconPreview(state: state, look: store.displayedLook(for: state),
                                             size: store.value.size, batteryStyle: batteryStyle)
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Style")).font(.callout).accessibilityHidden(true)
                    Picker(tr("Style"), selection: Binding(get: { store.value.style }, set: { style in
                        editingState = nil
                        store.selectStyle(style)
                    })) {
                        ForEach(BluetoothIconStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .accessibilityIdentifier("bluetooth-icon-style")
                }
                Divider()
                sizeSetting
            }

            if store.value.style == .custom {
                Card(title: tr("Customize each state")) {
                    ForEach(BluetoothIconState.allCases) { state in
                        if state != .connected { Divider() }
                        BluetoothIconCustomRow(state: state, store: store, editing: editingState == state) {
                            editingState = editingState == state ? nil : state
                        }
                        if editingState == state {
                            let look = store.value.look(for: state)
                            BluetoothIconColorEditor(state: state, store: store,
                                                     startingRGB: look.customColor ?? BluetoothIconColorEditor.readRGB(look.ink, scheme: scheme),
                                                     initiallyExpanded: initiallyShowsPlane) {
                                editingState = nil
                            }
                        }
                    }
                }
            }

            Button {
                editingState = nil
                store.reset()
            } label: {
                Label(tr("Reset appearance"), systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityIdentifier("bluetooth-icon-reset")
            .disabled(store.value == .default)
            .padding(.horizontal, 2)
        }
    }

    private var sizeSetting: some View {
        HStack(spacing: 8) {
            Text(tr("Icon size")).font(.callout).accessibilityHidden(true)
            Spacer(minLength: 4)
            Menu {
                Picker(tr("Icon size"), selection: Binding(get: { store.value.size }, set: store.selectSize)) {
                    ForEach(BluetoothIconSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }.labelsHidden().pickerStyle(.inline)
            } label: {
                Text(store.value.size.title)
            }
            .menuStyle(.borderedButton).controlSize(.small)
            .accessibilityLabel(tr("Icon size"))
            .accessibilityValue(store.value.size.title)
            .accessibilityIdentifier("bluetooth-icon-size")
        }
    }
}

private struct BluetoothIconPreview: View {
    let state: BluetoothIconState
    let look: BluetoothIconLook
    let size: BluetoothIconSize
    let batteryStyle: MenuBarBatteryStyle
    @Environment(\.colorScheme) private var scheme
    private let sample = 72

    var body: some View {
        let ring = state == .connected && batteryStyle == .ring ? sample : nil
        let percent = (Double(sample) / 100).formatted(.percent.locale(Localizer.shared.locale))
        let image = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: ring,
                                                    previewAppearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
        VStack(spacing: 5) {
            HStack(spacing: 2) {
                Image(nsImage: image).renderingMode(look.ink.isTemplate ? .template : .original)
                    .foregroundStyle(.primary)
                if state == .connected, batteryStyle == .percentage {
                    Text(percent).font(.caption2.monospacedDigit().weight(.semibold))
                }
            }
            .frame(width: 66, height: 30)
            .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 6))
            Text(state.title).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.title)
        .accessibilityValue(tr("%@, %@", look.glyph.title, look.ink.title))
    }
}

private struct BluetoothIconCustomRow: View {
    let state: BluetoothIconState
    let store: BluetoothIconAppearanceStore
    let editing: Bool
    let openColorEditor: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(state.title).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            glyphMenu
            colorButton
        }
    }

    private var glyphMenu: some View {
        let title = tr("Symbol for %@", state.title)
        let glyph = store.value.look(for: state).glyph
        return Menu {
            Picker(title, selection: Binding(get: { store.value.look(for: state).glyph },
                                             set: { store.setGlyph($0, for: state) })) {
                ForEach(BluetoothIconGlyph.allCases) { glyph in Text(glyph.title).tag(glyph) }
            }.labelsHidden().pickerStyle(.inline)
        } label: {
            Text(glyph.title)
        }
        .menuStyle(.borderedButton).controlSize(.small).fixedSize()
        .accessibilityLabel(title).accessibilityValue(glyph.title)
    }

    private var colorButton: some View {
        let ink = store.displayedLook(for: state).ink
        return Button(action: openColorEditor) {
            BluetoothInkSwatch(ink: ink, selected: editing).frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Color for %@", state.title)).accessibilityValue(ink.title)
        .accessibilityIdentifier("bluetooth-icon-edit-color-\(state.rawValue)")
        .accessibilityAddTraits(editing ? .isSelected : [])
        .help(tr("Color for %@", state.title))
    }
}
