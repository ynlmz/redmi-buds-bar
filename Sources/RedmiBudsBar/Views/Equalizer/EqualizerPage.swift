import BudsProtocol
import SwiftUI

struct EqualizerPage: View {
    let model: BudsViewModel
    let workspace: EqualizerWorkspace
    let openEditor: () -> Void

    private var active: ActiveEqualizer {
        ActiveEqualizer(state: model.state, library: workspace.library, preferredPersonalID: model.confirmedPersonalPresetID)
    }

    var body: some View {
        let active = active
        let capabilities = model.budsModel
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            summary(active)
            let firmware = capabilities.equalizerPresets.filter { $0 != .custom }
            if !firmware.isEmpty {
                section(tr("Built-in presets"), columns: firmwareColumns(firmware)) {
                    ForEach(firmware, id: \.self) { preset in
                        PresetTile(title: preset.title, selected: active.firmware == preset) {
                            model.setEqualizerPreset(preset)
                        }
                    }
                }
            }
            if capabilities.supportsCustomEqualizer {
                section(tr("Custom presets"), columns: 2) {
                    ForEach(CustomEqualizerPreset.allCases, id: \.self) { preset in
                        PresetTile(title: preset.title, curve: preset.curve, selected: active.app == preset,
                                   apply: { model.applyCustomPreset(preset) }) {
                            editButton(preset.title, curve: preset.curve)
                        }
                    }
                }
                personalPresets(active)
            }
        }
        .onDisappear { workspace.forgetDeletion() }
    }

    // MARK: Active equalizer

    private func summary(_ active: ActiveEqualizer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: active.title ?? tr("Waiting for earbuds…"))
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    status(active)
                }
                Spacer(minLength: 0)
                if model.equalizerApplyingTitle != nil { ProgressView().controlSize(.small).accessibilityHidden(true) }
                if model.budsModel.supportsCustomEqualizer {
                    Button { edit(active) } label: { Label(tr("Edit"), systemImage: "slider.vertical.3") }
                        .controlSize(.small)
                        .help(active.curve == nil ? tr("Create custom EQ") : tr("Edit active EQ"))
                        .accessibilityIdentifier("active-eq-edit")
                        .disabled(model.equalizerApplyingTitle != nil || active.editTarget == nil)
                }
            }
            if let curve = active.curve { EqualizerCurveChart(curve: curve).frame(height: 56) }
            if active.app?.suggestsNoiseCancelling == true, model.state.noiseMode != .noiseCancelling,
               model.budsModel.ambientSoundModes.contains(.noiseCancelling) {
                Button { model.setNoiseMode(.noiseCancelling) } label: {
                    Label(tr("Switch to noise cancelling for immersion"), systemImage: "headphones")
                }
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.rowInset)
        .background(Theme.groupFill, in: RoundedRectangle(cornerRadius: Theme.groupRadius, style: .continuous))
    }

    /// Progress and failure take the place of the description, so the page does not jump while applying.
    @ViewBuilder private func status(_ active: ActiveEqualizer) -> some View {
        if let applying = model.equalizerApplyingTitle {
            Note(text: tr("Applying %@…", applying)).accessibilityAddTraits(.updatesFrequently)
        } else if model.equalizerChangeFailed {
            Note(text: tr("Earbuds didn’t confirm the equalizer change."), tone: .warning)
        } else if let detail = active.detail {
            Note(text: detail)
        }
    }

    private func edit(_ active: ActiveEqualizer) {
        guard let target = active.editTarget else { return }
        workspace.draft = .init(title: active.title ?? tr("Custom EQ"), suggestedName: "",
                                session: EqualizerEditingSession(original: target, isLive: true))
        openEditor()
    }

    // MARK: Presets

    private func section<Content: View>(_ title: String, columns: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PresetTileMetrics.spacing), count: columns),
                      spacing: PresetTileMetrics.spacing, content: content)
        }
    }

    /// Four presets read best as two pairs; longer translations also need the wider columns.
    private func firmwareColumns(_ presets: [EqualizerPreset]) -> Int {
        presets.count != 4 && PresetTileMetrics.fit(presets.map(\.title), columns: 3, reserved: 20) ? 3 : 2
    }

    @ViewBuilder private func personalPresets(_ active: ActiveEqualizer) -> some View {
        if !workspace.library.presets.isEmpty {
            section(tr("My presets"), columns: PresetTileMetrics.fit(workspace.library.presets.map(\.name), columns: 2, reserved: 72) ? 2 : 1) {
                ForEach(workspace.library.presets) { preset in
                    PresetTile(title: preset.name, curve: preset.curve, selected: active.personal?.id == preset.id,
                               apply: { model.applySavedPreset(preset) }) {
                        personalMenu(preset)
                    }
                }
            }
        }
        if let deletion = workspace.lastDeletion {
            HStack {
                Note(text: tr("Deleted “%@”.", deletion.name))
                Spacer(minLength: 8)
                Button(tr("Undo"), action: workspace.undoDeletion).controlSize(.small)
            }
        }
    }

    private func editButton(_ title: String, curve: EqualizerCurve) -> some View {
        Button { editCopy(title, curve: curve) } label: { accessoryGlyph("pencil") }
            .buttonStyle(QuietButtonStyle(radius: 5))
            .padding(.trailing, 4)
            .help(tr("Edit a copy"))
            .accessibilityLabel(tr("Edit a copy of %@", title))
            .disabled(model.equalizerApplyingTitle != nil)
    }

    private func personalMenu(_ preset: SavedEqualizerPreset) -> some View {
        Menu {
            Button(tr("Edit a copy")) { editCopy(preset.name, curve: preset.curve) }
                .disabled(model.equalizerApplyingTitle != nil)
            Button(tr("Delete"), role: .destructive) { workspace.delete(preset) }
        } label: {
            accessoryGlyph("ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(QuietButtonStyle(radius: 5))
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.trailing, 4)
        .accessibilityLabel(tr("Options for %@", preset.name))
    }

    private func accessoryGlyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .medium))
            .opacity(0.75)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }

    private func editCopy(_ title: String, curve: EqualizerCurve) {
        workspace.draft = .init(title: title, suggestedName: tr("%@ copy", title),
                                session: EqualizerEditingSession(original: .custom(curve), isLive: false))
        openEditor()
    }
}
