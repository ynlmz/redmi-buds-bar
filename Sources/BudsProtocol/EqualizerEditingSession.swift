/// The editor keeps its starting point separate from device readback, which can lag behind sliders.
public struct EqualizerEditingSession: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case firmware(EqualizerPreset)
        case custom(EqualizerCurve)
        case saved(SavedEqualizerPreset)

        var startingCurve: EqualizerCurve {
            switch self {
            case .firmware: .flat // Built-in response curves are not exposed by the earbuds.
            case .custom(let curve): curve
            case .saved(let preset): preset.curve
            }
        }

        /// Whether the earbuds report this equalizer. Another app or phone may have changed it since the request.
        public func isActive(in state: DeviceState) -> Bool {
            switch self {
            case .firmware(let preset): state.equalizerPreset == preset
            case .custom, .saved: state.equalizerPreset == .custom && state.equalizerCurve == startingCurve
            }
        }
    }

    public let original: Target
    public let isLive: Bool
    public private(set) var curve: EqualizerCurve
    public private(set) var requestedTarget: Target?

    public init(original: Target, isLive: Bool) {
        self.original = original
        self.isLive = isLive
        curve = original.startingCurve
    }

    public var canReset: Bool {
        curve != original.startingCurve || (requestedTarget.map { $0 != original } ?? false)
    }

    /// Returns a write only for a changed live edit. The UI can display the draft immediately.
    public mutating func changeGain(_ gain: Int, at index: Int) -> Target? {
        let edited = curve.settingGain(gain, at: index)
        guard edited != curve else { return nil }
        curve = edited
        guard isLive else { return nil }
        requestedTarget = .custom(edited)
        return requestedTarget
    }

    /// A factory preset is restored by selecting it, not by writing the flat starting draft.
    public mutating func reset() -> Target? {
        guard canReset else { return nil }
        curve = original.startingCurve
        guard isLive else { return nil }
        requestedTarget = original
        return original
    }
}
