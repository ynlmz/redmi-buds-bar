import BudsProtocol
import SwiftUI

struct EqualizerCard: View {
    let state: DeviceState
    let capabilities: BudsModel
    let applying: String?
    let changeFailed: Bool
    let preferredPersonalPresetID: UUID?
    let selectFirmware: (EqualizerPreset) -> Void
    let selectCustom: (CustomEqualizerPreset) -> Void
    let applyManualCurve: (EqualizerCurve) -> Void
    let selectPersonal: (SavedEqualizerPreset) -> Void
    let enableNoiseCancelling: () -> Void
    private struct Editor {
        let title: String
        let suggestedName: String
        var session: EqualizerEditingSession
    }

    @State private var editor: Editor?
    @State private var showMorePresets = false
    @State private var personalPage = 0
    @AppStorage("personalEQPresets") private var libraryData = Data()

    private var library: EqualizerPresetLibrary {
        (try? EqualizerPresetLibrary(data: libraryData)) ?? EqualizerPresetLibrary()
    }

    private var activePersonalPreset: SavedEqualizerPreset? {
        activeCurve.flatMap { library.matching($0, preferredID: preferredPersonalPresetID) }
    }

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    private var activeCurve: EqualizerCurve? {
        state.equalizerPreset == .custom ? state.equalizerCurve : nil
    }

    private var activeAppPreset: CustomEqualizerPreset? {
        activePersonalPreset == nil ? activeCurve.flatMap(CustomEqualizerPreset.matching) : nil
    }

    private var activeTitle: String {
        if let activePersonalPreset { return activePersonalPreset.name }
        if let activeAppPreset { return activeAppPreset.title }
        if state.equalizerPreset == .custom { return tr("Custom EQ") }
        return state.equalizerPreset?.title ?? tr("Waiting for earbuds…")
    }

    private var activeDetail: String? {
        if activePersonalPreset != nil { return tr("Saved on this Mac") }
        if let activeAppPreset {
            return activeAppPreset.detail
        }
        switch state.equalizerPreset {
        case .standard, .balanced: return tr("Everyday balance")
        case .bass: return tr("More low-end punch")
        case .voice: return tr("Brings voices forward")
        case .treble: return tr("Brighter highs")
        case .volume: return tr("Louder sound")
        case .custom: return tr("Custom EQ on the earbuds")
        case nil: return nil
        }
    }

    var body: some View {
        Card(title: tr("Equalizer")) {
            if capabilities.supportsCustomEqualizer, let editor {
                manualEditor(editor)
            } else {
                presetBrowser
            }
        }
    }

    @ViewBuilder private var presetBrowser: some View {
        activeSummary

        let firmware = capabilities.equalizerPresets.filter { $0 != .custom }
        if !firmware.isEmpty {
            presetGroup(tr("Built-in presets")) {
                ForEach(firmware, id: \.self) { preset in
                    tile(preset.title, symbol: preset.tileSymbol, selected: state.equalizerPreset == preset) {
                        selectFirmware(preset)
                    }
                }
            }
        }

        if capabilities.supportsCustomEqualizer {
            presetGroup(tr("Custom presets")) {
                ForEach(CustomEqualizerPreset.allCases.filter { !CustomEqualizerPreset.genrePresets.contains($0) }, id: \.self) { preset in
                    tile(preset.title, symbol: preset.tileSymbol, selected: activeAppPreset == preset) {
                        selectCustom(preset)
                    }
                }
            }
        }

        if capabilities.supportsCustomEqualizer {
            GenrePresetSection(expanded: $showMorePresets, count: CustomEqualizerPreset.genrePresets.count) {
                VStack(spacing: 0) {
                    ForEach(CustomEqualizerPreset.genrePresets, id: \.self) { preset in
                        Divider().padding(.horizontal, 10)
                        copyablePreset(title: preset.title, detail: preset.detail, symbol: preset.tileSymbol,
                                       curve: preset.curve, selected: activeAppPreset == preset) {
                            selectCustom(preset)
                        }
                        .padding(.horizontal, 7)
                    }
                    Divider().padding(.horizontal, 10)
                    Label(tr("Use the pencil to edit a copy without applying it."), systemImage: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                }
            }

            if !library.presets.isEmpty {
                personalPresets
            }
        }

        if activeAppPreset?.suggestsNoiseCancelling == true, state.noiseMode != .noiseCancelling,
           capabilities.ambientSoundModes.contains(.noiseCancelling) {
            Button(action: enableNoiseCancelling) {
                Label(tr("Switch to noise cancelling for immersion"), systemImage: "headphones")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var personalPresets: some View {
        let presets = library.presets
        let pageSize = 3
        let pageCount = (presets.count + pageSize - 1) / pageSize
        let page = min(personalPage, max(0, pageCount - 1))
        let visiblePresets = presets.dropFirst(page * pageSize).prefix(pageSize)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(tr("My presets")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if pageCount > 1 {
                    Button { personalPage = page - 1 } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(tr("Previous page"))
                        .disabled(page == 0)
                    Text(tr("%d of %d", page + 1, pageCount))
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Button { personalPage = page + 1 } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel(tr("Next page"))
                        .disabled(page + 1 == pageCount)
                }
            }
            .controlSize(.small)
            VStack(spacing: 0) {
                ForEach(visiblePresets) { preset in
                    if preset.id != visiblePresets.first?.id { Divider().padding(.horizontal, 10) }
                    copyablePreset(title: preset.name, detail: nil, symbol: "slider.vertical.3",
                                   curve: preset.curve, selected: activePersonalPreset?.id == preset.id) {
                        selectPersonal(preset)
                    }
                    .padding(.horizontal, 7)
                }
            }
            .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private var activeEditTarget: EqualizerEditingSession.Target? {
        if let activePersonalPreset { return .saved(activePersonalPreset) }
        if let activeCurve { return .custom(activeCurve) }
        // Do not offer live editing until the original is known and can be restored.
        if let preset = state.equalizerPreset, preset != .custom { return .firmware(preset) }
        return nil
    }

    private var activeEQEditButton: some View {
        let title = activeCurve == nil ? tr("Create custom EQ") : tr("Edit active EQ")
        return Button {
            guard let target = activeEditTarget else { return }
            editor = Editor(title: activeTitle, suggestedName: "",
                            session: EqualizerEditingSession(original: target, isLive: true))
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .help(activeEditTarget == nil ? tr("Waiting for earbuds…") : title)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("active-eq-edit")
        .disabled(applying != nil || activeEditTarget == nil)
    }

    private func copyablePreset(title: String, detail: String?, symbol: String, curve: EqualizerCurve, selected: Bool,
                                apply: @escaping () -> Void) -> some View {
        CopyableEQPresetRow(title: title, detail: detail, symbol: symbol, selected: selected,
                            canEdit: applying == nil, apply: apply, editCopy: {
            editor = Editor(title: title, suggestedName: tr("%@ copy", title),
                            session: EqualizerEditingSession(original: .custom(curve), isLive: false))
        })
    }

    private func savePreset(_ name: String, curve: EqualizerCurve) -> String? {
        do {
            // Never overwrite a library we could not decode.
            var updated = libraryData.isEmpty ? EqualizerPresetLibrary() : try EqualizerPresetLibrary(data: libraryData)
            try updated.save(name, curve: curve)
            libraryData = try updated.encoded()
            self.editor = nil
            return nil
        } catch EqualizerPresetLibrary.NameError.alreadyUsed {
            return tr("A preset with that name already exists.")
        } catch EqualizerPresetLibrary.NameError.invalid {
            return tr("Enter a name from 1 to 40 characters.")
        } catch {
            return tr("Couldn’t save the preset.")
        }
    }

    private func manualEditor(_ editor: Editor) -> some View {
        ManualEqualizerEditor(
            title: editor.title,
            session: editor.session,
            applying: applying != nil,
            failed: changeFailed,
            changeGain: { index, gain in
                updateEditor { $0.changeGain(gain, at: index) }
            },
            reset: { updateEditor { $0.reset() } },
            retry: {
                if let target = self.editor?.session.requestedTarget { send(target) }
            },
            back: { self.editor = nil },
            suggestedName: editor.suggestedName,
            save: { savePreset($0, curve: editor.session.curve) }
        )
    }

    private func updateEditor(_ change: (inout EqualizerEditingSession) -> EqualizerEditingSession.Target?) {
        guard var editor else { return }
        let target = change(&editor.session)
        self.editor = editor
        if let target { send(target) }
    }

    private func send(_ target: EqualizerEditingSession.Target) {
        // The view model serializes writes and keeps only the newest queued target.
        switch target {
        case .firmware(let preset): selectFirmware(preset)
        case .custom(let curve): applyManualCurve(curve)
        case .saved(let preset): selectPersonal(preset)
        }
    }

    private var activeSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: activeAppPreset?.tileSymbol ?? state.equalizerPreset?.tileSymbol ?? "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Active preset"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(activeTitle)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let activeDetail {
                        Text(activeDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if capabilities.supportsCustomEqualizer {
                    activeEQEditButton
                }
            }

            if let activeCurve {
                EqualizerGainChart(curve: activeCurve)
            }
            if let applying {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).accessibilityHidden(true)
                    Text(tr("Applying %@…", applying))
                        .accessibilityAddTraits(.updatesFrequently)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if changeFailed {
                Label(tr("Earbuds didn’t confirm the equalizer change."), systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 9))
    }

    private func presetGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 6, content: content)
        }
    }

    private func tile(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
                    .frame(width: 15)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            .background(selected ? Theme.selectedFill : Theme.controlFill, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(selected ? Theme.accent.opacity(0.35) : .clear)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.98))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Displays the device's digital gain settings, not a measured acoustic frequency response.
struct EqualizerGainChart: View {
    let curve: EqualizerCurve

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("Band gains (dB)")).font(.caption2).foregroundStyle(.secondary)
            Canvas { context, size in
                let inset: CGFloat = 3
                let span = size.height - 2 * inset
                func point(at index: Int, gain: Int) -> CGPoint {
                    CGPoint(x: inset + (size.width - 2 * inset) * CGFloat(index) / CGFloat(curve.gains.count - 1),
                            y: inset + span * (1 - CGFloat(gain - EqualizerCurve.gainRange.lowerBound)
                                               / CGFloat(EqualizerCurve.gainRange.count - 1)))
                }

                var zero = Path()
                zero.move(to: point(at: 0, gain: 0))
                zero.addLine(to: point(at: curve.gains.count - 1, gain: 0))
                context.stroke(zero, with: .color(.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                let points = curve.gains.enumerated().map { point(at: $0.offset, gain: $0.element) }
                var line = Path()
                line.addLines(points)
                context.stroke(line, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                for point in points {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 1.7, y: point.y - 1.7, width: 3.4, height: 3.4)),
                                 with: .color(Theme.accent))
                }
            }
            .frame(height: 31)
            HStack {
                Text("62 Hz")
                Spacer()
                Text("16 kHz")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Band gains (dB)"))
        .accessibilityValue(zip(EqualizerCurve.bandFrequencies, curve.gains)
            .map { "\($0.0) Hz: \($0.1) dB" }.joined(separator: ", "))
    }
}

private extension EqualizerPreset {
    var tileSymbol: String {
        switch self {
        case .standard, .balanced: "waveform"
        case .bass: "speaker.wave.2"
        case .voice: "person.wave.2"
        case .treble: "sparkle"
        case .volume: "speaker.wave.3"
        case .custom: "slider.vertical.3"
        }
    }
}

private extension CustomEqualizerPreset {
    var tileSymbol: String {
        switch self {
        case .bassBoost: "speaker.wave.2"
        case .asmr: "ear"
        case .vocalClarity: "person.wave.2"
        case .night: "moon"
        case .rock: "guitars"
        case .pop: "music.note"
        case .acoustic: "guitars"
        case .electronic: "waveform.path"
        }
    }

    var detail: String {
        switch self {
        case .bassBoost: tr("Stronger bass with a gradual taper")
        case .asmr: tr("More detail in quiet sounds")
        case .vocalClarity: tr("Brings voices forward")
        case .night: tr("Gentler highs for quiet listening")
        case .rock: tr("Lifted bass and brighter highs")
        case .pop: tr("Forward vocals, softer highs")
        case .acoustic: tr("Gentle bass and added presence")
        case .electronic: tr("Deeper bass and crisp detail")
        }
    }
}
