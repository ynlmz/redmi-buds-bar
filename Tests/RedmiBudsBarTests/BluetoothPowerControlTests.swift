import Foundation
import Testing
@testable import RedmiBudsBar

@MainActor private func waitUntil(_ predicate: () -> Bool) async {
    let clock = ContinuousClock()
    let end = clock.now.advanced(by: .seconds(1))
    while !predicate() && clock.now < end {
        try? await Task.sleep(for: .milliseconds(3))
    }
}

@Test @MainActor func powerRequiresOptInAnActualStateChangeAndAuditsOnlyOneRequest() async {
    let power = BluetoothPowerControl()
    var requested: [Bool] = []
    var legacyReads = 0
    let run: (Bool) async -> Bool = { requested.append($0); return true }
    let read: () -> Bool? = { legacyReads += 1; return nil }
    power.request(false, current: true, permitted: false, run: run, readOnce: read)
    power.request(false, current: false, permitted: true, run: run, readOnce: read)
    power.request(false, current: nil, permitted: true, run: run, readOnce: read)
    #expect(power.target == nil)
    power.request(false, current: true, permitted: true, run: run, readOnce: read)
    power.request(false, current: true, permitted: true, run: run, readOnce: read)
    await waitUntil { !requested.isEmpty }
    #expect(requested == [false] && power.target == false)
    power.observe(true)
    #expect(power.target == false)
    power.observe(false)
    await waitUntil { power.target == nil }
    #expect(power.target == nil && power.failure == nil && legacyReads == 0)
}

@Test @MainActor func earlyPowerEventWaitsForHelperAndRejectionShowsError() async {
    let power = BluetoothPowerControl()
    power.request(true, current: false, permitted: true, run: { _ in false },
                  readOnce: { Issue.record("Must not try fallback after helper rejected"); return true })
    power.observe(true)
    #expect(power.target == true)
    await waitUntil { power.target == nil }
    #expect(power.failure == .helper)
}

@Test(.timeLimit(.minutes(1))) @MainActor
func boundedPowerFallbackNeedsActualStateAndReadsOnlyOnce() async throws {
    let control = BluetoothPowerControl()
    var reads = 0

    // A busy main actor (e.g. concurrent panel rendering) can outlast a polling
    // deadline. Wait for each real completion before issuing the next request.
    for expected in [false, true] {
        let (completed, signal) = AsyncStream<Int>.makeStream()
        var iterator = completed.makeAsyncIterator()
        control.request(true, current: false, permitted: true, run: { _ in true },
                        readOnce: { reads += 1; return expected }, timeout: .milliseconds(10)) { _ in
            signal.yield(reads)
            signal.finish()
        }
        let count = await iterator.next()
        try #require(count == (expected ? 2 : 1))
        #expect(control.target == nil)
        #expect(control.failure == (expected ? nil : .notConfirmed))
    }
    #expect(reads == 2)
}
