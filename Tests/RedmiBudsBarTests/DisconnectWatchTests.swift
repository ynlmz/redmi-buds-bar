import Testing
@testable import RedmiBudsBar

@Test @MainActor func disconnectFollowsSelectionWithoutDuplicatingSubscriptions() {
    let watch = DisconnectWatch()
    var callbacks: [(String) -> Void] = []
    var cancelled = 0, delivered = 0
    func select(_ id: String) {
        watch.select(id, register: { cb in callbacks.append(cb); return { cancelled += 1 } },
                     onDisconnect: { delivered += 1 })
    }
    select("A"); select("A"); select("B")
    #expect(callbacks.count == 2 && cancelled == 1)
    callbacks[0]("A"); callbacks[1]("A"); callbacks[1]("B")
    #expect(delivered == 1)
    select("A"); callbacks[0]("A"); callbacks[2]("A")
    #expect(delivered == 2)
    watch.clear(); callbacks[2]("A")
    #expect(delivered == 2 && cancelled == 3)
}
