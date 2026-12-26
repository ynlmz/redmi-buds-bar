import Observation

@MainActor
@Observable
final class BluetoothMenuRequests {
    struct Request: Equatable {
        let id: String
        let connect: Bool
    }

    private(set) var pending: Request?
    private(set) var failure: String?

    func begin(_ request: Request, powered: Bool, supported: Bool, connected: Bool) -> Bool {
        guard pending == nil, powered, supported, connected != request.connect else { return false }
        failure = nil
        pending = request
        return true
    }

    func finish(_ request: Request, succeeded: Bool, name: String) {
        guard pending == request else { return }
        pending = nil
        failure = succeeded ? nil : name
    }
}
