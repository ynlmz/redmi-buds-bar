import BudsProtocol
import SwiftUI

/// Everything used daily on one page: charge, listening mode, and the current value of the rest.
struct ControlsPage: View {
    let model: BudsViewModel
    let activeEqualizer: String?
    let navigate: (PanelPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            if let error = model.commandError { Note(text: error, tone: .warning) }
            BatteryStrip(battery: model.state.battery)
            if model.budsModel.hasNoiseControl { ListeningModeSection(model: model) }
            VStack(spacing: 8) {
                group(pages, row: pageRow)
                group(BudsToggle.allCases.filter { model.value(of: $0) != nil }) { toggle in
                    SettingToggle(title: toggle.title, isOn: model.value(of: toggle) ?? false) { model.set(toggle, to: $0) }
                        .groupRow()
                }
            }
        }
    }

    @ViewBuilder private func group<Item: Hashable, Row: View>(
        _ items: [Item], @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        if !items.isEmpty {
            RowGroup {
                ForEach(items, id: \.self) { item in
                    if item != items.first { RowDivider() }
                    row(item)
                }
            }
        }
    }

    private var pages: [PanelPage] {
        let caps = model.budsModel
        var pages: [PanelPage] = []
        if caps.hasEqualizer { pages.append(.equalizer) }
        if caps.hasGestures, !model.state.gestures.isEmpty { pages.append(.gestures) }
        if caps.supportsFindDevice { pages.append(.find) }
        return pages
    }

    @ViewBuilder private func pageRow(_ page: PanelPage) -> some View {
        switch page {
        case .equalizer:
            NavigationRow(title: tr("Equalizer"), symbol: "slider.vertical.3",
                          value: activeEqualizer, identifier: "open-equalizer") { navigate(.equalizer) }
        case .gestures:
            NavigationRow(title: tr("Gestures"), symbol: "hand.tap", identifier: "open-gestures") { navigate(.gestures) }
        default:
            NavigationRow(title: tr("Find my earbuds"), symbol: "speaker.wave.2",
                          value: model.findingTarget == nil ? nil : tr("Playing sound"),
                          identifier: "open-find") { navigate(page) }
        }
    }
}

private struct ListeningModeSection: View {
    let model: BudsViewModel

    var body: some View {
        let state = model.state
        let caps = model.budsModel
        VStack(alignment: .leading, spacing: 10) {
            ListeningModeControl(modes: caps.ambientSoundModes, active: state.noiseMode,
                                 pending: model.noiseModeChange.pending, select: model.setNoiseMode)
            if model.noiseModeChange == .failed {
                Note(text: tr("Earbuds didn’t confirm the change."), tone: .warning)
            }
            if state.noiseMode == .noiseCancelling, !caps.noiseCancellingStrengths.isEmpty,
               let strength = state.noiseCancellingStrength {
                strengthPicker(tr("Noise cancelling level"), options: caps.noiseCancellingStrengths,
                               selection: strength, label: \.title, set: model.setNoiseCancellingStrength)
            }
            if state.noiseMode == .transparency, !caps.transparencyStrengths.isEmpty,
               let strength = state.transparencyStrength {
                strengthPicker(tr("Transparency type"), options: caps.transparencyStrengths,
                               selection: strength, label: \.title, set: model.setTransparencyStrength)
            }
        }
    }

    /// Offers the model's options, plus the reported value if the model table does not list it.
    private func strengthPicker<T: Hashable>(
        _ title: String, options: [T], selection: T, label: KeyPath<T, String>, set: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(title)
            SegmentedControl(options: options.contains(selection) ? options : options + [selection],
                             selection: selection, title: { $0[keyPath: label] }, onSelect: set)
        }
        .allowsHitTesting(model.noiseModeChange.pending == nil)
    }
}
