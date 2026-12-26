import Foundation

/// An equalizer the user can ask for: a preset stored in the firmware or a curve written to its custom slot.
public enum EqualizerChoice: Equatable, Sendable {
    case firmware(EqualizerPreset)
    case curve(EqualizerCurve, personal: SavedEqualizerPreset? = nil)

    public var command: Command {
        switch self {
        case .firmware(let preset): .setEqualizerPreset(preset)
        case .curve(let curve, _): .setCustomEqualizer(curve)
        }
    }

    public var personalID: UUID? {
        if case .curve(_, let personal) = self { return personal?.id }
        return nil
    }

    func matches(_ state: DeviceState) -> Bool {
        switch self {
        case .firmware(let preset): state.equalizerPreset == preset
        case .curve(let curve, _): state.equalizerPreset == .custom && state.equalizerCurve == curve
        }
    }
}

/// Serializes equalizer writes. One change is written and read back at a time; of everything chosen
/// in the meantime only the newest choice is applied afterwards. The earbuds' readback stays authoritative.
public struct EqualizerChange: Equatable, Sendable {
    public private(set) var pending: EqualizerChoice?
    public private(set) var queued: EqualizerChoice?
    public private(set) var failed = false
    /// The personal preset the earbuds confirmed. Their readback alone cannot tell equal curves apart.
    public private(set) var confirmedPersonalID: UUID?
    private var readback = DeviceState()

    public init() {}

    /// The choice to announce while a change is in flight. The queued one is the user's latest wish.
    public var latest: EqualizerChoice? { queued ?? pending }

    /// Returns the choice to write now, or nil if it is queued or already active.
    public mutating func request(_ choice: EqualizerChoice, current: DeviceState) -> EqualizerChoice? {
        if let pending {
            queued = choice == pending ? nil : choice
            return nil
        }
        guard failed || !choice.matches(current) else {
            confirmedPersonalID = choice.personalID
            return nil
        }
        pending = choice
        readback = DeviceState()
        failed = false
        return choice
    }

    /// Applies an event to `state`, keeping unrelated reports from replacing the equalizer while a
    /// change is in flight. Returns true once the readback confirms the pending choice.
    public mutating func apply(_ event: BudsEvent, to state: inout DeviceState, model: BudsModel.Identifier) -> Bool {
        let previous = state
        var confirmed = false
        if case .equalizerReadback = event, let pending {
            readback.apply(event, model: model)
            if pending.matches(readback) {
                state.equalizerPreset = readback.equalizerPreset
                state.equalizerCurve = readback.equalizerCurve ?? state.equalizerCurve
                confirmedPersonalID = pending.personalID
                self.pending = nil
                confirmed = true
            }
        } else {
            state.apply(event, model: model)
            if pending != nil {
                state.equalizerPreset = previous.equalizerPreset
                state.equalizerCurve = previous.equalizerCurve
            } else if state.equalizerPreset != previous.equalizerPreset || state.equalizerCurve != previous.equalizerCurve {
                // The earbuds reported another equalizer since; the old failure no longer describes them.
                failed = false
            }
        }
        let curveChangedElsewhere = !confirmed && state.equalizerCurve != previous.equalizerCurve
        if pending == nil, state.equalizerPreset != .custom || curveChangedElsewhere { confirmedPersonalID = nil }
        return confirmed
    }

    public mutating func fail() {
        pending = nil
        failed = true
    }

    /// Hands out the queued choice once nothing is in flight.
    public mutating func takeQueued() -> EqualizerChoice? {
        guard pending == nil, let next = queued else { return nil }
        queued = nil
        return next
    }
}
