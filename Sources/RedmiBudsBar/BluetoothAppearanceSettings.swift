import AppKit
import SwiftUI

/// Device-independent previews and preferences for the Bluetooth status item.
struct BluetoothAppearanceSettings: View {
    let store: BluetoothIconAppearanceStore
    let batteryStyle: MenuBarBatteryStyle
    let colorPanel: BluetoothAppearanceColorPanel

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
                        BluetoothIconPreview(state: state, look: store.value.look(for: state),
                                             size: store.value.size, batteryStyle: batteryStyle)
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Style")).font(.callout).accessibilityHidden(true)
                    Picker(tr("Style"), selection: Binding(get: { store.value.style }, set: { style in
                        colorPanel.dismiss()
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
                        BluetoothIconCustomRow(state: state, store: store, colorPanel: colorPanel)
                    }
                }
            }

            Button {
                colorPanel.dismiss()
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
        .onDisappear { colorPanel.dismiss() }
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
    let colorPanel: BluetoothAppearanceColorPanel
    @State private var paletteOpen = false

    var body: some View {
        HStack(spacing: 8) {
            Text(state.title).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            glyphMenu
            paletteButton
        }
        .accessibilityIdentifier("bluetooth-icon-custom-\(state.rawValue)")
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

    private var paletteButton: some View {
        let ink = store.value.look(for: state).ink
        return Button { paletteOpen.toggle() } label: {
            InkSwatch(ink: ink, selected: false).frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Color for %@", state.title)).accessibilityValue(ink.title)
        .help(tr("Color for %@", state.title))
        .popover(isPresented: $paletteOpen, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 9) {
                Text(tr("Color")).font(.caption.weight(.semibold))
                HStack(spacing: 2) {
                    ForEach(BluetoothIconPaletteColor.allCases, id: \.self) { color in
                        let option = BluetoothIconInk.palette(color)
                        Button {
                            paletteOpen = false
                            colorPanel.dismiss()
                            store.setInk(option, for: state)
                        } label: {
                            InkSwatch(ink: option, selected: ink == option).frame(width: 25, height: 25)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(color.title).accessibilityLabel(color.title)
                        .accessibilityAddTraits(ink == option ? .isSelected : [])
                    }
                }
                Divider()
                Button(tr("Custom color…")) {
                    paletteOpen = false
                    // Let the native popover relinquish focus before ordering the native color panel.
                    colorPanel.presentAfterClosingPopover(color: ink.nsColor) { store.setInk(.rgb($0), for: state) }
                }
                .buttonStyle(.borderless)
            }
            .padding(12)
        }
    }
}

private struct InkSwatch: View {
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
        .accessibilityHidden(true)
    }
}
