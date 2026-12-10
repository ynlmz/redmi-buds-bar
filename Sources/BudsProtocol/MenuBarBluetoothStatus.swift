/// Radio power and connections are separate from the Redmi Buds control session.
public enum MenuBarBluetoothStatus: Equatable, Sendable {
    case unavailable, off, on, connected

    public init(powerOn: Bool?, connectedDeviceCount: Int) {
        switch powerOn {
        case nil: self = .unavailable
        case false: self = .off
        case true: self = connectedDeviceCount > 0 ? .connected : .on
        }
    }

    public func opensBudsPanel(optionHeld: Bool, hasConnectedBuds: Bool) -> Bool {
        self == .connected && hasConnectedBuds && !optionHeld
    }
}
