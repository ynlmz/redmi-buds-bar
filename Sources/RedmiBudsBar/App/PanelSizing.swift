import Foundation

/// Size samples and queued frame updates belong to one host, not just one panel mode.
/// An old detached SwiftUI tree may still deliver geometry after that mode is reopened.
struct PanelSizing {
    private(set) var host = UUID()
    private(set) var contentHeight: CGFloat = 200
    private var resizeQueued = false

    mutating func replaceHost(initialHeight: CGFloat) -> UUID {
        host = UUID()
        contentHeight = initialHeight
        resizeQueued = false
        return host
    }

    @discardableResult
    mutating func measure(_ height: CGFloat, from host: UUID) -> Bool {
        guard self.host == host, height.isFinite, height > 0, height != contentHeight else { return false }
        contentHeight = height
        return true
    }

    mutating func queueResize() -> UUID? {
        guard !resizeQueued else { return nil }
        resizeQueued = true
        return host
    }

    mutating func beginResize(for host: UUID) -> Bool {
        guard self.host == host, resizeQueued else { return false }
        resizeQueued = false
        return true
    }

    func height(clampedTo available: CGFloat) -> CGFloat {
        min(max(contentHeight, 80), max(1, available))
    }
}
