/// Tracks a UI request separately from the noise mode last reported by the earbuds.
public enum NoiseModeChange: Equatable, Sendable {
    case idle
    case waiting(AmbientSoundMode)
    case failed

    public var pending: AmbientSoundMode? {
        if case .waiting(let mode) = self { return mode }
        return nil
    }

    /// Use device-reported state, never a guess. A supported third mode enters at the first mode.
    public static func shortcutTarget(current: AmbientSoundMode?, supported: [AmbientSoundMode],
                                      between pair: NoiseShortcutPair = .default) -> AmbientSoundMode? {
        NoiseShortcutCycle(legacyPair: pair).nextMode(after: current, supported: supported)
    }

    public mutating func begin(_ mode: AmbientSoundMode, current: AmbientSoundMode?) -> Bool {
        guard pending == nil, mode != current else { return false }
        self = .waiting(mode)
        return true
    }

    public mutating func confirm(_ reported: AmbientSoundMode?) -> Bool {
        guard let pending, reported == pending else { return false }
        self = .idle
        return true
    }

    public mutating func expire() {
        if pending != nil { self = .failed }
    }
}
