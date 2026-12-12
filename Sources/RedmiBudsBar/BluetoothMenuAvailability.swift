import Foundation
import IOBluetooth
import Observation

/// A targeted remote-name read. Paired, recently seen, and a cached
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
        guard IOBluetoothHostController.default()?.powerState.rawValue == 1,
              let device = IOBluetoothDevice(addressString: id), device.addressString == id,
              device.isPaired(), !device.isConnected() else { return false }
        let previous = device.lastNameUpdate
        let started = Date()
        // 4096 × 0.625 ms = 2.56 seconds. Never open a link or run an inquiry.
        guard device.remoteNameRequest(nil, withPageTimeout: 0x1000) == kIOReturnSuccess else { return false }
        return fresh(previous: previous, started: started, updated: device.lastNameUpdate, finished: Date())
    }
}

/// One timer per visible Bluetooth menu. No scanning and no persistent cache.
/// The timer wakes for the next eligible read, current deadline, or proof expiry.
@MainActor @Observable
final class BluetoothMenuAvailability {
    typealias Instant = ContinuousClock.Instant
    typealias Probe = (String, @escaping @MainActor (Bool) -> Void) -> DispatchWorkItem

    private struct Attempt {
        let id: String
        let token = UUID()
        let started: Instant
        var deadline: Instant { started + .seconds(4) }
    }

    private let probe: Probe
    private let now: () -> Instant
    private var replies: [String: Instant] = [:]
    private var targets: [String] = []
    private var refresh: (() -> Void)?
    private var work: DispatchWorkItem?
    private var timer: Task<Void, Never>?
    private var current: Attempt?
    private var lastID: String?
    private var misses = 0
    private var nextRead: Instant?
    private(set) var nextWake: Instant?

    init(now: @escaping () -> Instant = { .now }, probe: @escaping Probe = BluetoothNameCheck.start) {
        self.now = now
        self.probe = probe
    }

    func responded(_ id: String) -> Bool {
        guard let expiry = replies[id] else { return false }
        // Even if a timer is delayed (e.g. sleep), never accept a stale click.
        return now() < expiry
    }

    func stop() {
        timer?.cancel()
        timer = nil
        nextWake = nil
        nextRead = nil
        current = nil
        work?.cancel()
        work = nil
        refresh = nil
        targets = []
        lastID = nil
        replies.removeAll()
        misses = 0
    }

    func observe(_ ids: [String], refresh: @escaping () -> Void) {
        guard targets != ids else { return }
        guard !ids.isEmpty else { stop(); return }
        targets = ids
        self.refresh = refresh
        replies = replies.filter { ids.contains($0.key) }
        misses = 0
        if let attempt = current, !ids.contains(attempt.id) {
            current = nil
            work?.cancel()
            work = nil
        }
        // Debounce quick glances. Repeated UI updates with the same targets do
        // not move the deadline or produce new reads.
        if nextRead == nil { nextRead = now() + .milliseconds(350) }
        schedule()
    }

    private func schedule() {
        guard let read = nextRead else { return }
        let deadline = current?.deadline ?? read
        let wake = min(deadline, replies.values.min() ?? deadline)
        if nextWake == wake { return }
        timer?.cancel()
        nextWake = wake
        timer = Task { [weak self] in
            do { try await Task.sleep(until: wake, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            self?.wakeIfDue()
        }
    }

    func wakeIfDue() {
        guard let wake = nextWake, now() >= wake else { return }
        timer?.cancel()
        timer = nil
        nextWake = nil
        let instant = now()
        if replies.values.contains(where: { $0 <= instant }) {
            replies = replies.filter { $0.value > instant }
        }
        if let attempt = current {
            if instant >= attempt.deadline {
                work?.cancel()
                finish(attempt, success: false)
            } else { schedule() }
            return
        }
        guard let read = nextRead, instant >= read else { schedule(); return }
        refresh?()
        guard !targets.isEmpty else { return }
        let index = lastID.flatMap { targets.firstIndex(of: $0) }.map { ($0 + 1) % targets.count } ?? 0
        let attempt = Attempt(id: targets[index], started: now())
        current = attempt
        nextRead = attempt.started + .seconds(2)
        lastID = attempt.id
        schedule()
        let item = probe(attempt.id) { [weak self] success in self?.finish(attempt, success: success) }
        if current?.token == attempt.token { work = item }
    }

    private func finish(_ attempt: Attempt, success: Bool) {
        guard current?.token == attempt.token else { return }
        // Re-read pairing and power before accepting even a successful reply.
        refresh?()
        guard current?.token == attempt.token else { return }
        current = nil
        work = nil
        let instant = now()
        if success && instant < attempt.deadline {
            replies[attempt.id] = instant + .seconds(8)
            misses = 0
        } else {
            replies[attempt.id] = nil
            misses += 1
        }
        // One outstanding request. Budget ~6s per round (15s after three
        // completely unanswered rounds) and never start more than one per 2s.
        let round = misses >= 3 * targets.count ? 15_000 : 6_000
        let spacing = Duration.milliseconds(max(2_000, round / targets.count))
        nextRead = max(instant + .milliseconds(350), attempt.started + spacing)
        schedule()
    }
}
