import BudsProtocol

/// What the earbuds report as their equalizer, matched with the presets this app knows by name.
struct ActiveEqualizer {
    let firmware: EqualizerPreset?
    /// Nil for firmware presets: the earbuds do not expose those curves.
    let curve: EqualizerCurve?
    let personal: SavedEqualizerPreset?
    let app: CustomEqualizerPreset?

    init(state: DeviceState, library: EqualizerPresetLibrary, preferredPersonalID: SavedEqualizerPreset.ID?) {
        firmware = state.equalizerPreset
        curve = state.equalizerPreset == .custom ? state.equalizerCurve : nil
        personal = curve.flatMap { library.matching($0, preferredID: preferredPersonalID) }
        app = personal == nil ? curve.flatMap(CustomEqualizerPreset.matching) : nil
    }

    var title: String? {
        personal?.name ?? app?.title ?? (firmware == .custom ? tr("Custom EQ") : firmware?.title)
    }

    var detail: String? {
        if personal != nil { return tr("Saved on this Mac") }
        if let app { return app.detail }
        return switch firmware {
        case .standard, .balanced: tr("Everyday balance")
        case .bass: tr("More low-end punch")
        case .voice: tr("Brings voices forward")
        case .treble: tr("Brighter highs")
        case .volume: tr("Louder sound")
        case .custom: tr("Custom EQ on the earbuds")
        case nil: nil
        }
    }

    /// Nil until the original is known, because live editing must be able to restore it.
    var editTarget: EqualizerEditingSession.Target? {
        if let personal { return .saved(personal) }
        if let curve { return .custom(curve) }
        if let firmware, firmware != .custom { return .firmware(firmware) }
        return nil
    }
}

extension CustomEqualizerPreset {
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
