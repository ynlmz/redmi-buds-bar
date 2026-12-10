import Foundation
import Testing
@testable import RedmiBudsBar

@MainActor private final class ManualClock {
    final class Job {
        let seconds: TimeInterval
        let fire: @MainActor () -> Void
        var cancelled = false
        init(_ seconds: TimeInterval, _ fire: @escaping @MainActor () -> Void) {
            self.seconds = seconds; self.fire = fire
        }
    }
    var jobs: [Job] = []
    func schedule(_ delay: TimeInterval, _ tolerance: TimeInterval,
                  _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let job = Job(delay, action); jobs.append(job)
        return { job.cancelled = true }
    }
}

@Test @MainActor func wakeDuringWarmupDoesNotStartASecondAttempt() {
    let clock = ManualClock(), sut = ConnectionCoordinator(schedule: clock.schedule)
    var attempts = 0
    sut.attempt = { attempts += 1 }
    sut.start(); sut.reconcile(); sut.reconcile()
    #expect(clock.jobs.map(\.seconds) == [15])
    sut.connectedNotice(); sut.connectedNotice(); sut.woke()
    #expect(clock.jobs.map(\.seconds) == [15, 2] && clock.jobs[0].cancelled)
    clock.jobs[0].fire(); clock.jobs[1].fire(); clock.jobs[1].fire()
    #expect(attempts == 1)
    sut.stateChanged(.connecting); sut.stateChanged(.connected); sut.woke(); sut.connectedNotice()
    #expect(clock.jobs.count == 2 && attempts == 1)
}

@Test @MainActor func retiredHandshakeDeadlinesCannotTearDownNextSession() {
    let clock = ManualClock(), sut = ConnectionCoordinator(schedule: clock.schedule)
    var failures: [String] = []
    sut.beginHandshake { failures.append("old") }
    sut.beginHandshake { failures.append("new") }
    clock.jobs[0].fire(); clock.jobs[1].fire(); clock.jobs[1].fire()
    #expect(failures == ["new"])
    sut.beginHandshake { failures.append("after stop") }
    sut.stop(); clock.jobs[2].fire()
    #expect(failures == ["new"])
}

@Test @MainActor func fallbackIsBoundedAndStopsWhenConnected() {
    let clock = ManualClock(), sut = ConnectionCoordinator(schedule: clock.schedule)
    sut.attempt = { sut.reconcile() }
    sut.start(); sut.reconcile()
    for index in 0..<4 { clock.jobs[index].fire() }
    #expect(clock.jobs.map(\.seconds) == [15, 30, 60, 120, 120])
    sut.stateChanged(.connected)
    clock.jobs[4].fire(); sut.woke()
    #expect(clock.jobs.count == 5)
    sut.stateChanged(.disconnected)
    #expect(clock.jobs.last?.seconds == 15)
    sut.stop(); sut.attempt = nil
}
