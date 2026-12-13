import BudsProtocol
import Foundation

/// Event-driven reconnect lifecycle. Owns the retry, service warm-up and handshake deadlines;
/// none repeats, and no retry is armed while a session is opening or connected.
@MainActor
final class ConnectionCoordinator {
    typealias Schedule = (_ delay: TimeInterval, _ tolerance: TimeInterval,
                          _ action: @escaping @MainActor () -> Void) -> () -> Void
    private let schedule: Schedule
    private var state = BudsViewModel.Connection.deviceNotFound
    private var watching = false
    private var retriedBusyChannel = false
    private var backoff = ReconnectBackoff()
    private var retry, settle, handshake: Deadline?
    var attempt: (() -> Void)?

    private final class Deadline {
        var cancelTimer: (() -> Void)?
        var active = true
        func cancel() { active = false; cancelTimer?(); cancelTimer = nil }
    }

    init(schedule: @escaping Schedule) { self.schedule = schedule }

    static func systemSchedule(_ delay: TimeInterval, _ tolerance: TimeInterval,
                               _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in onMain { action() } }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    private func after(_ delay: TimeInterval, tolerance: TimeInterval = 0,
                       _ action: @escaping @MainActor () -> Void) -> Deadline {
        let deadline = Deadline()
        deadline.cancelTimer = schedule(delay, tolerance) { [weak deadline] in
            guard let deadline, deadline.active else { return }
            deadline.cancel()
            action()
        }
        return deadline
    }

    func start() { watching = true }
    func stop() { watching = false; reset(); endHandshake() }
    func reset() {
        retry?.cancel(); retry = nil
        settle?.cancel(); settle = nil
        backoff.reset()
        retriedBusyChannel = false
    }
    func stateChanged(_ new: BudsViewModel.Connection) {
        state = new
        if state != .connecting && state != .controlsUnavailable {
            retriedBusyChannel = false
            settle?.cancel(); settle = nil
        }
        if state == .connected { backoff.reset() }
        reconcile()
    }
    private var canRetry: Bool { watching && (state == .disconnected || state == .deviceNotFound) }

    /// Do not feed an already linked but busy control channel into the offline
    /// backoff forever. Allow one release window, then wait for user action or
    /// an actual disconnect / login-session change.
    func retryBusyChannelOnce() {
        guard watching, state == .controlsUnavailable, !retriedBusyChannel else { return }
        retriedBusyChannel = true
        settle = after(2) { [weak self] in
            guard let self, self.watching, self.state == .controlsUnavailable else { return }
            self.settle = nil
            self.attempt?()
        }
    }
    func reconcile() {
        guard canRetry, settle == nil else {
            retry?.cancel(); retry = nil
            return
        }
        guard retry == nil else { return }
        let delay = TimeInterval(backoff.nextDelay())
        retry = after(delay, tolerance: min(5, delay * 0.1)) { [weak self] in
            self?.retry = nil
            self?.attempt?()
        }
    }
    func woke() {
        guard canRetry, settle == nil else { return }
        reset(); attempt?()
    }
    func connectedNotice() {
        guard canRetry, settle == nil else { return }
        reset()
        settle = after(2) { [weak self] in
            self?.settle = nil
            self?.attempt?()
        }
    }
    func beginHandshake(onTimeout: @escaping () -> Void) {
        endHandshake()
        handshake = after(20, onTimeout)
    }
    func endHandshake() { handshake?.cancel(); handshake = nil }
}
