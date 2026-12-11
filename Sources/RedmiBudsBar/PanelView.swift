import BudsProtocol
import SwiftUI

// Use the property wrapper without requiring the newer SDK's SwiftUI macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// Sections of the connected panel, shown one at a time through the tab bar.
enum PanelTab: String, CaseIterable {
    case noise, equalizer, extras, gestures

    var symbol: String {
        switch self {
        case .noise: "waveform"
        case .equalizer: "slider.vertical.3"
        case .extras: "sparkles"
        case .gestures: "hand.tap"
        }
    }

    var title: String {
        switch self {
        case .noise: tr("Sound")
        case .equalizer: tr("Equalizer")
        case .extras: tr("Extras")
        case .gestures: tr("Gestures")
        }
    }
}

enum BudsPanelPage: Equatable {
    case controls, settings, shortcuts, appearance

    var back: Self {
        switch self {
        case .controls, .settings: .controls
        case .shortcuts, .appearance: .settings
        }
    }
}

/// Reports content height independently of the window's scroll viewport.
struct PanelView: View {
    let model: BudsViewModel
    let shortcuts: GlobalShortcuts
    let deviceMenu: BluetoothDeviceMenu
    let bluetoothAppearance: BluetoothIconAppearanceStore
    let colorPanel: BluetoothAppearanceColorPanel
    let onContentHeightChange: (CGFloat) -> Void
    @AppStorage("selectedPanelTab") private var storedTab = PanelTab.noise.rawValue
    @ViewState private var page = BudsPanelPage.controls
    @AppStorage(Blueutil.preferenceKey) private var powerEnabled = false
    @AppStorage(MenuBarIconStyle.defaultsKey) private var iconStyle = MenuBarIconStyle.earbuds
    @AppStorage(MenuBarBatteryStyle.defaultsKey) private var batteryStyle = MenuBarBatteryStyle.current
    private let localizer = Localizer.shared

    private var availableTabs: [PanelTab] {
        let caps = model.budsModel
        var tabs: [PanelTab] = []
        if caps.hasNoiseControl { tabs.append(.noise) }
        if caps.hasEqualizer { tabs.append(.equalizer) }
        if ExtrasCard.hasContent(model) { tabs.append(.extras) }
        if caps.hasGestures, !model.state.gestures.isEmpty { tabs.append(.gestures) }
        return tabs
    }

    private func currentTab(in tabs: [PanelTab]) -> PanelTab? {
        let stored = PanelTab(rawValue: storedTab)
        return tabs.first { $0 == stored } ?? tabs.first
    }

    var body: some View {
        ScrollView {
            content
                .padding(14)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                    onContentHeightChange(height)
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Theme.panelWidth)
        .environment(\.locale, localizer.locale)
        .onChange(of: iconStyle) { _, newStyle in
            if newStyle != .bluetooth, page == .appearance { page = .settings }
        }
    }

    private var content: some View {
        VStack(spacing: 12) {
            HeaderView(model: model, page: $page)
            if page == .shortcuts {
                ShortcutsSettings(
                    shortcuts: shortcuts, powerEnabled: powerEnabled,
                    helperAvailable: powerEnabled && Blueutil.executable() != nil,
                    noiseCycleSetting: NoiseShortcutCycleSetting(preferences: model.noiseShortcutPreferences,
                                                                 supportedModes: model.noiseShortcutSupportedModes),
                    deviceShortcuts: DeviceShortcutsCard(menu: deviceMenu, shortcuts: shortcuts)
                )
            } else if page == .appearance && iconStyle == .bluetooth {
                BluetoothAppearanceSettings(store: bluetoothAppearance, batteryStyle: batteryStyle, colorPanel: colorPanel)
            } else if page == .settings || page == .appearance {
                SettingsCard(model: model, iconStyle: $iconStyle, openShortcuts: { page = .shortcuts },
                             openAppearance: { page = .appearance })
            } else if model.connection == .connected {
                if let error = model.commandError {
                    Text(verbatim: error).font(.caption).foregroundStyle(.secondary)
                }
                let tabs = availableTabs
                if let selection = currentTab(in: tabs) {
                    if tabs.count > 1 {
                        TabBar(tabs: tabs, selection: selection) { storedTab = $0.rawValue }
                    }
                    tabContent(selection)
                }
                BatteryCard(battery: model.state.battery,
                            bothInCase: model.state.bothEarbudsInCase(for: model.budsModel.id))
            } else {
                OfflineCard(model: model)
            }
        }
    }

    @ViewBuilder private func tabContent(_ tab: PanelTab) -> some View {
        switch tab {
        case .noise: NoiseCard(model: model)
        case .equalizer:
            EqualizerCard(
                state: model.state,
                capabilities: model.budsModel,
                applying: model.equalizerApplyingTitle,
                changeFailed: model.equalizerChangeFailed,
                preferredPersonalPresetID: model.confirmedPersonalPresetID,
                selectFirmware: { model.setEqualizerPreset($0) },
                selectCustom: { model.applyCustomPreset($0) },
                applyManualCurve: { model.applyCustomCurve($0) },
                selectPersonal: { model.applySavedPreset($0) },
                enableNoiseCancelling: { model.setNoiseMode(.noiseCancelling) }
            )
        case .extras: ExtrasCard(model: model)
        case .gestures: GesturesCard(model: model)
        }
    }
}

/// Labeled navigation keeps secondary features discoverable without a separate settings tab.
struct TabBar: View {
    let tabs: [PanelTab]
    let selection: PanelTab
    let onSelect: (PanelTab) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { tab in
                let isSelected = tab == selection
                Button { onSelect(tab) } label: {
                    Label(tab.title, systemImage: tab.symbol)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isSelected ? Theme.selectedFill : .clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle(scale: 0.92))
                .help(tab.title)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct HeaderView: View {
    let model: BudsViewModel
    @Binding var page: BudsPanelPage

    private var dotColor: Color {
        switch model.connection {
        case .connected: .green
        case .connecting: .orange
        case .disconnected, .deviceNotFound: .secondary
        }
    }

    private var statusText: String {
        switch model.connection {
        case .connected: tr("Connected")
        case .connecting: tr("Connecting...")
        case .disconnected: tr("Disconnected")
        case .deviceNotFound: tr("No earbuds paired")
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "headphones")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .background(Theme.selectedFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: model.deviceName).font(.headline).lineLimit(1)
                Label {
                    Text(statusText).font(.caption).foregroundStyle(.secondary)
                } icon: {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                }
            }
            Spacer()
            if model.connection == .connected && page == .controls {
                action(tr("Refresh"), symbol: "arrow.clockwise") { model.refresh() }
            }
            action(page == .controls ? tr("Settings") : tr("Back"),
                   symbol: page == .controls ? "gearshape" : "chevron.backward") {
                page = page == .controls ? .settings : page.back
            }
        }
        .padding(.horizontal, 2)
    }

    private func action(_ title: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(title)
        .help(title)
    }
}

struct OfflineCard: View {
    let model: BudsViewModel

    var body: some View {
        Card {
            VStack(spacing: 10) {
                if model.connection == .connecting {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(tr("Opening the earbud controls…")).font(.callout).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "headphones").font(.title2).foregroundStyle(.secondary)
                    Text(model.connection == .deviceNotFound
                         ? tr("Pair your REDMI Buds in System Settings, then reconnect.")
                         : tr("Open the case or connect the earbuds to this Mac."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if let error = model.lastError {
                        Text(verbatim: error).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Button(tr("Reconnect")) { model.reconnect() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct BatteryCard: View {
    let battery: BatteryStatus
    let bothInCase: Bool

    var body: some View {
        Card(title: tr("Battery")) {
            HStack(alignment: .top, spacing: 8) {
                BatteryGauge(title: tr("Left"), symbol: "earbud.left", level: battery.left)
                BatteryGauge(title: tr("Right"), symbol: "earbud.right", level: battery.right)
                BatteryGauge(title: tr("Case"), symbol: "battery.100", level: battery.case)
            }
            if bothInCase {
                Text(tr("Earbuds are in the case")).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct NoiseCard: View {
    let model: BudsViewModel

    var body: some View {
        let state = model.state
        let caps = model.budsModel
        Card(title: tr("Noise control")) {
            HStack(spacing: 6) { modeButtons(caps.ambientSoundModes) }
                .disabled(model.noiseModeChange.pending != nil)
            if model.noiseModeChange == .failed {
                Label(tr("Earbuds didn’t confirm the change."), systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.noiseModeChange.pending == nil {
                if state.noiseMode == .noiseCancelling, !caps.noiseCancellingStrengths.isEmpty,
                   let strength = state.noiseCancellingStrength {
                    levelPicker(
                        title: tr("Noise cancelling level"),
                        options: options(caps.noiseCancellingStrengths, including: strength),
                        selection: strength, label: \.title, set: model.setNoiseCancellingStrength)
                }
                if state.noiseMode == .transparency, !caps.transparencyStrengths.isEmpty,
                   let strength = state.transparencyStrength {
                    levelPicker(
                        title: tr("Transparency type"), options: options(caps.transparencyStrengths, including: strength),
                        selection: strength, label: \.title, set: model.setTransparencyStrength)
                }
            }
        }
    }

    @ViewBuilder private func modeButtons(_ modes: [AmbientSoundMode]) -> some View {
        ForEach(modes, id: \.self) { mode in
            let key: KeyEquivalent = mode == .noiseCancelling ? "1" : mode == .transparency ? "2" : "3"
            ModeTile(title: mode.title, symbol: mode.symbol, isSelected: model.state.noiseMode == mode) {
                model.setNoiseMode(mode)
            }
            .keyboardShortcut(key, modifiers: .command)
        }
    }

    /// The model's options, plus the reported value if the model table does not list it.
    private func options<T: Hashable>(_ listed: [T], including current: T) -> [T] {
        listed.contains(current) ? listed : listed + [current]
    }

    private func levelPicker<T: Hashable>(
        title: String, options: [T], selection: T, label: KeyPath<T, String>, set: @escaping (T) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            SegmentedControl(options: options, selection: selection, title: { $0[keyPath: label] }, onSelect: set)
        }
    }
}

struct ExtrasCard: View {
    let model: BudsViewModel

    /// Whether the model offers anything in this card.
    static func hasContent(_ model: BudsViewModel) -> Bool {
        let caps = model.budsModel
        let state = model.state
        return caps.supportsFindDevice
            || (caps.supportsWearingDetection && state.wearingDetection != nil)
            || (caps.supportsAdaptiveNoiseCancelling && state.adaptiveNoiseCancelling != nil)
            || (caps.supportsAdaptiveSound && state.adaptiveSound != nil)
            || (caps.supportsDoubleConnection && state.doubleConnection != nil)
            || (caps.supportsAutoAnswer && state.autoAnswer != nil)
    }

    var body: some View {
        let state = model.state
        let caps = model.budsModel
        Card(title: tr("Extras")) {
            if caps.supportsFindDevice {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Find my earbuds")).font(.callout)
                    HStack(spacing: 8) {
                        if caps.supportsFindPerEarbud {
                            findButton(.left, title: tr("Left"))
                            findButton(.right, title: tr("Right"))
                        } else {
                            findButton(.both, title: tr("Find"))
                        }
                    }
                    Text(tr("Plays a loud sound. Remove the earbuds from your ears first."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if caps.supportsWearingDetection, let value = state.wearingDetection {
                SettingToggle(title: tr("Wearing detection"), isOn: value, onChange: model.setWearingDetection)
            }
            if caps.supportsAdaptiveNoiseCancelling, let value = state.adaptiveNoiseCancelling {
                SettingToggle(title: tr("Adaptive noise cancelling"), isOn: value, onChange: model.setAdaptiveNoiseCancelling)
            }
            if caps.supportsAdaptiveSound, let value = state.adaptiveSound {
                SettingToggle(title: tr("Adaptive sound"), isOn: value, onChange: model.setAdaptiveSound)
            }
            if caps.supportsDoubleConnection, let value = state.doubleConnection {
                SettingToggle(title: tr("Dual device connection"), isOn: value, onChange: model.setDoubleConnection)
            }
            if caps.supportsAutoAnswer, let value = state.autoAnswer {
                SettingToggle(title: tr("Auto-answer calls"), isOn: value, onChange: model.setAutoAnswer)
            }
        }
    }

    private func findButton(_ target: FindTarget, title: String) -> some View {
        let active = model.findingTarget == target
        return Button {
            model.toggleFind(target)
        } label: {
            Label(active ? tr("Stop") : title, systemImage: active ? "stop.fill" : "speaker.wave.2.fill")
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                .background(active ? Color.red.opacity(0.85) : Theme.controlFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct GesturesCard: View {
    let model: BudsViewModel

    var body: some View {
        Card(title: tr("Gestures")) {
            ForEach(TapType.displayOrder.filter { model.budsModel.supports(tap: $0) }, id: \.self) { tap in
                if let assignment = model.state.gestures.first(where: { $0.tap == tap }) {
                    row(tap: tap, assignment: assignment)
                }
            }
            cycleSection
        }
    }

    private func row(tap: TapType, assignment: GestureAssignment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tap.title).font(.callout)
            HStack(spacing: 8) {
                picker(tap: tap, position: .left, code: assignment.left)
                picker(tap: tap, position: .right, code: assignment.right)
            }
        }
    }

    private func picker(tap: TapType, position: EarbudPosition, code: UInt8) -> some View {
        var options = model.budsModel.gestureActions(for: tap).map { (code: $0, title: tap.actionTitle(code: $0) ?? "") }
        if !options.contains(where: { $0.code == code }) {
            options.append((code, tr("Unknown (0x%02lX)", Int(code))))
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(position == .left ? tr("Left") : tr("Right")).font(.caption2).foregroundStyle(.secondary)
            Picker(tap.title, selection: Binding(
                get: { code }, set: { model.setGesture(tap: tap, position: position, action: $0) }
            )) {
                ForEach(options, id: \.code) { Text($0.title).tag($0.code) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var cycleSection: some View {
        let usesNoiseControl = model.state.gestures.first(where: { $0.tap == .long })
            .map { $0.left == LongGestureAction.ambientSoundControl.rawValue || $0.right == LongGestureAction.ambientSoundControl.rawValue } ?? false
        if usesNoiseControl, !model.budsModel.ambientSoundCycles.isEmpty, let cycle = model.state.ambientSoundCycle {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Long press cycles through")).font(.callout)
                HStack(spacing: 8) {
                    cyclePicker(position: .left, value: cycle.left)
                    cyclePicker(position: .right, value: cycle.right)
                }
            }
        }
    }

    private func cyclePicker(position: EarbudPosition, value: AmbientSoundCycle?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(position == .left ? tr("Left") : tr("Right")).font(.caption2).foregroundStyle(.secondary)
            Picker("", selection: Binding(
                get: { value }, set: { if let cycle = $0 { model.setAmbientSoundCycle(position: position, cycle: cycle) } }
            )) {
                if value == nil { Text("-").tag(AmbientSoundCycle?.none) }
                ForEach(model.budsModel.ambientSoundCycles, id: \.self) { Text($0.title).tag(AmbientSoundCycle?.some($0)) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsCard: View {
    let model: BudsViewModel
    @Binding var iconStyle: MenuBarIconStyle
    let openShortcuts: () -> Void
    let openAppearance: () -> Void
    @AppStorage(BudsViewModel.lowBatteryDefaultsKey) private var lowBattery = true
    @ViewState private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Card(title: tr("Settings")) {
            if model.pairedDevices.count > 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Device")).font(.callout)
                    Picker(tr("Device"), selection: Binding(
                        get: { model.selectedDeviceID ?? "" }, set: { model.selectDevice($0) }
                    )) {
                        ForEach(model.pairedDevices, id: \.id) { Text(verbatim: $0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
            AppLanguageSetting(localizer: .shared)
            MenuBarIconSetting(style: $iconStyle, openAppearance: openAppearance)
            MenuBarBatterySetting()
            BluetoothPowerSetting()
            SettingToggle(title: tr("Low battery notification (below 15%)"), isOn: lowBattery) { lowBattery = $0 }
            SettingToggle(title: tr("Launch at login"), isOn: launchAtLogin) { newValue in
                LaunchAtLogin.setEnabled(newValue)
                launchAtLogin = LaunchAtLogin.isEnabled
            }
            if model.connection == .connected && !model.budsModel.isTestedOnHardware
                && model.budsModel.id != .buds6Lite {
                Text(tr("Support for this model has not been tested on hardware."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            ShortcutsSettingsLink(open: openShortcuts)
            Divider()
            Button { NSApplication.shared.terminate(nil) } label: {
                Label(tr("Quit"), systemImage: "power")
            }
            .keyboardShortcut("q")
        }
    }
}
