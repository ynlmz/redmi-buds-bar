import Foundation
import IOBluetooth
import Testing
@testable import RedmiBudsBar

/// The only radio-facing operations here are spies. No framework device, system
/// preferences, power helper or Bluetooth connection is used.
@MainActor private final class ReachabilityFixture {
    struct Read {
        let id: String
        let reply: @MainActor (Bool) -> Void
        let work: DispatchWorkItem
    }
    let a = BluetoothMenuDevice(id: "A", name: "Redmi Buds 6 Lite", connected: false, supported: true)
    let b = BluetoothMenuDevice(id: "B", name: "Redmi Buds 6 Lite", connected: false, supported: true)
    let live = BluetoothMenuDevice(id: "C", name: "Speaker", connected: true, supported: true)
    let keyboard = BluetoothMenuDevice(id: "K", name: "Keyboard", connected: false, supported: false)
    lazy var devices = [a, b, live, keyboard]
    var power: Bool? = true
    var now = ContinuousClock.now + .seconds(3600)
    var reads: [Read] = []
    var opened: [String] = [], closed: [String] = []
    func advance(_ delay: Duration) {
        now += delay
        availability.wakeIfDue()
    }
    lazy var availability = BluetoothMenuAvailability(now: { [unowned self] in now }, probe: { [unowned self] id, reply in
            let work = DispatchWorkItem {}
            reads.append(Read(id: id, reply: reply, work: work))
            return work
        })
    lazy var menu: BluetoothDeviceMenu = {
        let menu = BluetoothDeviceMenu(powerOptIn: { false }, hasPowerHelper: { false },
            runPower: { _ in Issue.record("No power changes expected"); return false },
            defaults: UserDefaults(suiteName: UUID().uuidString)!, availability: availability,
            pairedEndpoints: { [unowned self] in
                devices.map { row in
                    PairedAudioEndpoint(row: row, open: { [unowned self] receiver in
                        opened.append(row.id); receiver.onResult?(false); return kIOReturnSuccess
                    }, close: { [unowned self] in closed.append(row.id); return kIOReturnSuccess })
                }
            })
        menu.power = { [unowned self] in power }
        return menu
    }()
}

@Test func nameCheckRejectsCachedMissingAndFutureTimestamps() {
    let start = Date(timeIntervalSinceReferenceDate: 100)
    let old = start.addingTimeInterval(-2), end = start.addingTimeInterval(1)
    func fresh(_ stamp: Date?, previous: Date? = nil) -> Bool {
        BluetoothNameCheck.fresh(previous: previous, started: start, updated: stamp, finished: end)
    }
    #expect(!fresh(nil))
    #expect(!fresh(old))
    #expect(!fresh(start, previous: start))
    #expect(!fresh(end, previous: end))
    #expect(!fresh(end.addingTimeInterval(1)))
    #expect(fresh(end, previous: old))
}

@Test @MainActor func noAutomaticReadsWhenHiddenOffUnknownOrWithoutEligibleTargets() {
    let f = ReachabilityFixture()
    for _ in 0..<100 {
        f.devices = [f.live, f.keyboard]
        f.menu.panelDidOpen()
        f.menu.update()
        f.advance(.seconds(60))
        #expect(f.menu.action(for: f.live) == .disconnect)
        #expect(f.menu.action(for: f.keyboard) == nil)
        #expect(f.availability.nextWake == nil)
        f.menu.panelDidClose()
    }
    f.devices = [f.a, f.b]
    for _ in 0..<100 {
        f.menu.panelDidOpen()
        f.advance(.milliseconds(300))
        f.menu.panelDidClose()
        f.advance(.seconds(60))
    }
    for value: Bool? in [false, nil] {
        f.power = value
        f.menu.panelDidOpen()
        #expect(f.menu.action(for: f.a) == nil)
        f.advance(.seconds(60))
        #expect(f.availability.nextWake == nil)
        f.menu.panelDidClose()
    }
    #expect(f.reads.isEmpty && f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func targetedReadGatesOnlyTheCorrectIdentityAndConsumesTheResult() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    for _ in 0..<100 { f.menu.update() }
    f.advance(.milliseconds(349))
    #expect(f.reads.isEmpty)
    f.advance(.milliseconds(1))
    #expect(f.reads.map(\.id) == ["A"])
    #expect(f.menu.action(for: f.a) == nil)
    #expect(f.menu.action(for: f.live) == .disconnect)
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened.isEmpty)
    let first = try #require(f.reads.first)
    first.reply(false)
    #expect(f.menu.action(for: f.a) == nil)
    f.advance(.seconds(3))
    #expect(f.reads.map(\.id) == ["A", "B"])
    first.reply(true)
    #expect(f.menu.action(for: f.a) == nil)
    let second = try #require(f.reads.last)
    second.reply(true)
    #expect(f.menu.action(for: f.b) == .connect)
    #expect(f.menu.action(for: f.a) == nil)
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened.isEmpty)
    f.menu.changeConnection(.init(id: "B", connect: true))
    f.menu.changeConnection(.init(id: "B", connect: true))
    #expect(f.opened == ["B"])
    #expect(f.menu.action(for: f.b) == nil)
    f.menu.changeConnection(.init(id: "C", connect: false))
    #expect(f.closed == ["C"])
}

@Test @MainActor func panelCloseCancelsWorkAndLateRepliesCannotConfirmNewChecks() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    f.advance(.milliseconds(350))
    let read = try #require(f.reads.first)
    f.menu.panelDidClose()
    #expect(read.work.isCancelled)
    #expect(f.availability.nextWake == nil)
    f.advance(.seconds(600))
    #expect(f.reads.count == 1)
    f.menu.panelDidOpen()
    f.advance(.milliseconds(350))
    let current = try #require(f.reads.last)
    read.reply(true)
    #expect(f.menu.action(for: f.a) == nil)
    current.reply(true)
    #expect(f.menu.action(for: f.a) == .connect)
    f.menu.panelDidClose()
    f.menu.panelDidOpen()
    #expect(f.menu.action(for: f.a) == nil)
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func menuProofDoesNotSurviveLinkChangesUnpairingOrLossOfPower() throws {
    let f = ReachabilityFixture()
    for event in 0..<4 {
        f.menu.panelDidOpen()
        f.advance(.milliseconds(350))
        let current = try #require(f.reads.last)
        current.reply(true)
        #expect(f.menu.action(for: f.a) == .connect)
        switch event {
        case 0: f.power = false
        case 1: f.power = nil
        case 2: f.devices = [f.live]
        default: f.devices = [.init(id: "A", name: f.a.name, connected: true, supported: true)]
        }
        f.menu.update()
        #expect(f.availability.nextWake == nil)
        f.power = true
        f.devices = [f.a, f.b]
        f.menu.update()
        #expect(f.menu.action(for: f.a) == nil)
        f.menu.changeConnection(.init(id: "A", connect: true))
        f.menu.panelDidClose()
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func delayedTimerCannotPermitExpiredProbeOrExpiredConnectClick() throws {
    let f = ReachabilityFixture()
    f.devices = [f.a]
    f.menu.panelDidOpen()
    f.advance(.milliseconds(350))
    let first = try #require(f.reads.first)
    f.now += .seconds(4)
    first.reply(true)
    #expect(f.menu.action(for: f.a) == nil)
    f.advance(.seconds(2))
    let current = try #require(f.reads.last)
    current.reply(true)
    #expect(f.menu.action(for: f.a) == .connect)
    f.now += .seconds(8)
    #expect(f.menu.action(for: f.a) == nil)
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened.isEmpty)
}

@Test @MainActor func noOverlapWhenProbesTimeOutAndStaleResultsCannotConfirmAnotherTarget() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    f.advance(.milliseconds(350))
    let first = try #require(f.reads.first)
    f.advance(.seconds(3))
    #expect(f.reads.count == 1)
    f.advance(.seconds(1))
    #expect(first.work.isCancelled)
    f.advance(.milliseconds(350))
    #expect(f.reads.map(\.id) == ["A", "B"])
    first.reply(true)
    #expect(!f.availability.responded("A"))
    #expect(!f.availability.responded("B"))
    #expect(f.opened.isEmpty)
}

@Test @MainActor func staleResponseRevalidatesPowerAndPairedTargetBeforeShowingConnect() throws {
    let f = ReachabilityFixture()
    for event in 0..<4 {
        f.devices = [f.a, f.b]
        f.power = true
        f.menu.panelDidOpen()
        f.advance(.milliseconds(350))
        let current = try #require(f.reads.last)
        switch event {
        case 0: f.power = false
        case 1: f.devices = [f.b]
        case 2: f.devices = [f.a, .init(id: "A", name: f.a.name, connected: true, supported: true)]
        default: f.devices = [.init(id: "A", name: f.a.name, connected: false, supported: false)]
        }
        current.reply(true)
        #expect(f.menu.action(for: f.a) == nil)
        f.menu.changeConnection(.init(id: "A", connect: true))
        f.menu.panelDidClose()
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func oneMinuteVisibilityCheckBudgetAndBackoff() {
    for responds in [false, true] {
        let f = ReachabilityFixture()
        f.devices = [f.a]
        f.menu.panelDidOpen()
        for _ in 0..<600 {
            let count = f.reads.count
            f.advance(.milliseconds(100))
            if f.reads.count > count { f.reads.last?.reply(responds) }
        }
        let count = f.reads.count
        #expect(count == (responds ? 10 : 6))
        f.menu.panelDidClose()
        for _ in 0..<600 { f.advance(.milliseconds(100)) }
        #expect(f.reads.count == count && f.availability.nextWake == nil)
        #expect(f.opened.isEmpty && f.closed.isEmpty)
    }
}

@Test @MainActor func manyTargetsUseStableRoundRobinAndAnAggregateRateLimit() {
    let f = ReachabilityFixture()
    f.devices = (0..<5).map { .init(id: String($0), name: "Speaker", connected: false, supported: true) }
    f.devices += [f.a, f.live, f.keyboard]
    f.menu.panelDidOpen()
    for _ in 0..<600 {
        let count = f.reads.count
        f.advance(.milliseconds(100))
        if f.reads.count > count { f.reads.last?.reply(true) }
    }
    #expect(f.reads.count == 30)
    #expect(f.reads.map(\.id) == Array(repeating: ["A", "0", "1", "2", "3", "4"], count: 5).flatMap { $0 })
    #expect(!f.availability.responded("A"))
    #expect(f.availability.responded("4"))
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func nativeMenuTimerStartsOnceAndDoesNotWakeAfterClosing() async throws {
    let f = ReachabilityFixture()
    f.now = .now
    f.devices = [f.a]
    let (stream, signal) = AsyncStream<String>.makeStream()
    f.availability = BluetoothMenuAvailability(probe: { id, reply in
        signal.yield(id)
        signal.finish()
        reply(true)
        return DispatchWorkItem {}
    })
    f.menu.panelDidOpen()
    let guardTask = Task { try? await Task.sleep(for: .seconds(3)); signal.finish() }
    defer { guardTask.cancel() }
    var iterator = stream.makeAsyncIterator()
    let first = await iterator.next()
    #expect(first == "A")
    #expect(f.menu.action(for: f.a) == .connect)
    f.menu.panelDidClose()
    #expect(f.availability.nextWake == nil && !f.availability.responded("A"))
}
