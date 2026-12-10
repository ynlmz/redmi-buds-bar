/// Fallback connection checks slow down when the earbuds stay away.
/// Explicit reconnects and Bluetooth events are not subject to this delay.
public struct ReconnectBackoff: Sendable {
    private var delay = 15

    public init() {}

    public mutating func nextDelay() -> Int {
        let next = delay
        delay = min(delay * 2, 120)
        return next
    }

    public mutating func reset() {
        delay = 15
    }
}
