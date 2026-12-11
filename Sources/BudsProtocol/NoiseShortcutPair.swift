/// The unordered choice of two modes, with a deliberate first mode for entering
/// the pair from a third one. Raw values are stable preference identifiers.
public enum NoiseShortcutPair: String, CaseIterable, Sendable {
    case noiseCancellingTransparency = "noise-cancelling-transparency"
    case noiseCancellingOff = "noise-cancelling-off"
    case transparencyOff = "transparency-off"

    public static let `default`: Self = .noiseCancellingTransparency

    public var first: AmbientSoundMode {
        switch self {
        case .noiseCancellingTransparency, .noiseCancellingOff: .noiseCancelling
        case .transparencyOff: .transparency
        }
    }

    public var second: AmbientSoundMode {
        switch self {
        case .noiseCancellingTransparency: .transparency
        case .noiseCancellingOff, .transparencyOff: .off
        }
    }

    public func isSupported(by modes: [AmbientSoundMode]) -> Bool {
        modes.contains(first) && modes.contains(second)
    }

    public static func available(for modes: [AmbientSoundMode]) -> [Self] {
        allCases.filter { $0.isSupported(by: modes) }
    }
}
