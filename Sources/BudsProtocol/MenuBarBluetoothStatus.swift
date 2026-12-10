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
