/// Radio power and connections are separate from the Redmi Buds control session.
public enum MenuBarBluetoothStatus: Equatable, Sendable {
    case unavailable, off, on, connected

    public init(powerOn: Bool?, connectedDeviceCount: Int) {
        guard let powerOn else {
            self = .unavailable
            return
        }
        self = powerOn ? (connectedDeviceCount > 0 ? .connected : .on) : .off
    }

    public func opensBudsPanel(optionHeld: Bool, hasConnectedBuds: Bool) -> Bool {
        self == .connected && hasConnectedBuds && !optionHeld
    }
}

/// The event source is authoritative only after it reports a definite radio state.
public enum BluetoothPowerObservation: Equatable, Sendable {
    case awaitingEvent
    case unavailable
    case reported(isOn: Bool)

    public var needsFallback: Bool {
        if case .reported = self { return false }
        return true
    }

    public func resolved(using fallback: () -> Bool?) -> Bool? {
        if case .reported(let isOn) = self { return isOn }
        return fallback()
    }
}
