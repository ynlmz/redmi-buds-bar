import Foundation

/// One subscription for the chosen device. A queued callback from an unregistered subscription
/// must not affect a later selection, even when the same device has since been reselected.
@MainActor
final class DisconnectWatch {
    private var selection: String?
    private var generation = UUID()
    private var cancel: (() -> Void)?

    func clear() {
        generation = UUID()
        selection = nil
        cancel?()
        cancel = nil
    }

    func select(_ id: String, register: (@escaping (String) -> Void) -> (() -> Void)?,
                onDisconnect: @escaping () -> Void) {
        guard selection != id || cancel == nil else { return }
        clear()
        selection = id
        let token = generation
        cancel = register { [weak self] reportedID in
            guard let self, self.generation == token, self.selection == reportedID else { return }
            onDisconnect()
        }
    }
}
