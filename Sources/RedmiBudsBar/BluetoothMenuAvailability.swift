import Foundation
import IOBluetooth
import Observation

/// An explicit, targeted remote-name read. Paired, recently seen, and a cached
/// name are NOT evidence of a current response. A reply is not audio readiness.
enum BluetoothNameCheck {
    private static let queue = DispatchQueue(label: "RedmiBudsBar.nameCheck", qos: .userInitiated)

    static func fresh(previous: Date?, started: Date, updated: Date?, finished: Date) -> Bool {
        guard let updated else { return false }
        return updated >= started && updated <= finished && updated > (previous ?? .distantPast)
    }

    /// Keep the synchronous framework call off the main actor. Unlike an async
    /// delegate this cannot call a released target after the panel has closed.
    /// Cancelling drops queued work; macOS owns an already-issued name request.
    static func start(_ id: String, reply: @escaping @MainActor (Bool) -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem {
            let result = read(id)
            DispatchQueue.main.async { reply(result) }
        }
        queue.async(execute: work)
        return work
    }

    private static func read(_ id: String) -> Bool {
        guard let device = IOBluetoothDevice(addressString: id), device.addressString == id,
              device.isPaired(), !device.isConnected() else { return false }
        let previous = device.lastNameUpdate
        let started = Date()
        // 4096 × 0.625 ms = 2.56 seconds. Never open a link or run an inquiry.
        guard device.remoteNameRequest(nil, withPageTimeout: 0x1000) == kIOReturnSuccess else { return false }
        return fresh(previous: previous, started: started, updated: device.lastNameUpdate, finished: Date())
    }
}

/// One user-selected device, one check, one short-lived reply per panel.
/// No discovery task, repeating timer, or persistent reachability cache.
@MainActor @Observable
final class BluetoothMenuAvailability {
    typealias Probe = (String, @escaping @MainActor (Bool) -> Void) -> DispatchWorkItem
    enum State: Equatable { case unknown, checking, unconfirmed, responded }

    private let probe: Probe
    private let now: () -> ContinuousClock.Instant
    private let timeout: Duration
    private let lifetime: Duration
    private var work: DispatchWorkItem?
    private var timer: Task<Void, Never>?
    private var attempt: UUID?
    private var limit: ContinuousClock.Instant?
    private(set) var id: String?
    private var state: State = .unknown
    var checking: Bool { state == .checking }

    init(timeout: Duration = .seconds(4), lifetime: Duration = .seconds(8),
         now: @escaping () -> ContinuousClock.Instant = { .now },
         probe: @escaping Probe = BluetoothNameCheck.start) {
        self.timeout = timeout
        self.lifetime = lifetime
        self.now = now
        self.probe = probe
    }

    func status(_ id: String) -> State {
        guard self.id == id else { return .unknown }
        // Even if a timer is delayed (e.g. sleep), never accept a stale click.
        if let limit, now() >= limit { return checking ? .unconfirmed : .unknown }
        return state
    }

    func reset() {
        attempt = nil
        timer?.cancel()
        timer = nil
        work?.cancel()
        work = nil
        limit = nil
        id = nil
        state = .unknown
    }

    func check(_ id: String, refresh: @escaping @MainActor () -> Void) {
        guard !checking else { return }
        reset()
        self.id = id
        state = .checking
        let token = UUID()
        attempt = token
        expire(after: timeout, token: token)
        let item = probe(id) { [weak self] success in
            guard let self, self.attempt == token, self.checking else { return }
            // The paired inventory can change without a link notification.
            refresh()
            guard self.attempt == token else { return }
            let valid = success && self.status(id) == .checking
            self.work = nil
            self.timer?.cancel()
            self.limit = nil
            self.state = valid ? .responded : .unconfirmed
            if valid { self.expire(after: self.lifetime, token: token) }
        }
        if checking { work = item }
    }

    private func expire(after delay: Duration, token: UUID) {
        let end = now().advanced(by: delay)
        limit = end
        timer = Task { [weak self] in
            do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
            guard let self, self.attempt == token else { return }
            if self.checking {
                self.work?.cancel()
                self.work = nil
                self.state = .unconfirmed
            } else {
                self.reset()
            }
        }
    }
}
