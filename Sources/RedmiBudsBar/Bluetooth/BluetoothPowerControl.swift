import Observation

@MainActor
@Observable
final class BluetoothPowerControl {
    enum Failure: Equatable { case helper, notConfirmed }
    private(set) var target: Bool?
    private(set) var failure: Failure?
    private var observation: Bool?
    private var helperAccepted = false
    private var deadline: Task<Void, Never>?
    private var completion: ((Failure?) -> Void)?

    func request(_ on: Bool, current: Bool?, permitted: Bool,
                 run: @escaping (Bool) async -> Bool,
                 readOnce: @escaping () -> Bool?,
                 timeout: Duration = .seconds(3), completion: ((Failure?) -> Void)? = nil) {
        guard permitted, let current, current != on, target == nil else { return }
        self.completion = completion
        target = on
        failure = nil
        helperAccepted = false
        observation = current
        Task { [weak self] in
            let accepted = await run(on)
            guard let self else { return }
            if !accepted { self.finish(.helper); return }
            self.helperAccepted = true
            if self.observation == on { self.finish(nil); return }
            self.deadline = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled, let self else { return }
                self.finish(readOnce() == on ? nil : .notConfirmed)
            }
        }
    }

    func observe(_ value: Bool?) {
        observation = value
        if let target, helperAccepted && target == value { finish(nil) }
    }

    private func finish(_ error: Failure?) {
        deadline?.cancel()
        deadline = nil
        failure = error
        target = nil
        helperAccepted = false
        let notify = completion
        completion = nil
        notify?(error)
    }
}
