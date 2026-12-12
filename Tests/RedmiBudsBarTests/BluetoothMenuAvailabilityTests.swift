import AppKit
import IOBluetooth
import SwiftUI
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
    var now = ContinuousClock.now
    var reads: [Read] = []
    var opened: [String] = [], closed: [String] = []
    var timeout: Duration = .seconds(4)
    var lifetime: Duration = .seconds(8)
    lazy var availability = BluetoothMenuAvailability(timeout: timeout, lifetime: lifetime,
        now: { [unowned self] in now }, probe: { [unowned self] id, reply in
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

@Test @MainActor func openingAndRefreshingMenuNeverProbesOrConnects() {
    let f = ReachabilityFixture()
    for _ in 0..<100 {
        f.menu.panelDidOpen()
        f.menu.update()
        #expect(f.menu.action(for: f.a) == .check)
        #expect(f.menu.action(for: f.live) == .disconnect)
        #expect(f.menu.action(for: f.keyboard) == nil)
        f.menu.changeConnection(.init(id: "A", connect: true))
        f.menu.checkAvailability(id: "K")
        f.menu.checkAvailability(id: "C")
        f.menu.checkAvailability(id: "missing")
        f.menu.panelDidClose()
        f.menu.checkAvailability(id: "A")
    }
    for value: Bool? in [false, nil] {
        f.power = value
        f.menu.panelDidOpen()
        #expect(f.menu.action(for: f.a) == nil)
        f.menu.checkAvailability(id: "A")
        f.menu.panelDidClose()
    }
    #expect(f.reads.isEmpty && f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func targetedCheckGatesOnlyTheCorrectIdentityAndConsumesTheResult() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "A")
    f.menu.checkAvailability(id: "B")
    f.menu.checkAvailability(id: "A")
    #expect(f.reads.map(\.id) == ["A"])
    #expect(f.menu.action(for: f.a) == .checking)
    #expect(f.menu.action(for: f.live) == .disconnect)
    let first = try #require(f.reads.first)
    first.reply(false)
    #expect(f.availability.status("A") == .unconfirmed)
    #expect(f.menu.action(for: f.a) == .check)
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened.isEmpty)
    f.menu.checkAvailability(id: "A")
    first.reply(true)
    #expect(f.menu.action(for: f.a) == .checking)
    let second = try #require(f.reads.last)
    second.reply(true)
    #expect(f.menu.action(for: f.a) == .connect)
    #expect(f.menu.action(for: f.b) == .check)
    f.menu.changeConnection(.init(id: "B", connect: true))
    #expect(f.opened.isEmpty)
    f.menu.changeConnection(.init(id: "A", connect: true))
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened == ["A"])
    #expect(f.menu.action(for: f.a) == .check)
    f.menu.changeConnection(.init(id: "C", connect: false))
    #expect(f.closed == ["C"])
}

@Test @MainActor func panelCloseCancelsWorkAndLateRepliesCannotConfirmNewChecks() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "A")
    let read = try #require(f.reads.first)
    f.menu.panelDidClose()
    #expect(read.work.isCancelled)
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "A")
    let current = try #require(f.reads.last)
    read.reply(true)
    #expect(f.menu.action(for: f.a) == .checking)
    current.reply(true)
    #expect(f.menu.action(for: f.a) == .connect)
    f.menu.panelDidClose()
    f.menu.panelDidOpen()
    #expect(f.menu.action(for: f.a) == .check)
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func menuProofDoesNotSurviveLinkChangesUnpairingOrLossOfPower() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    for event in 0..<4 {
        f.menu.checkAvailability(id: "A")
        let current = try #require(f.reads.last)
        current.reply(true)
        #expect(f.menu.action(for: f.a) == .connect)
        switch event {
        case 0: f.power = false
        case 1: f.power = nil
        case 2: f.devices = [f.b]
        default: f.devices = [.init(id: "A", name: f.a.name, connected: true, supported: true)]
        }
        f.menu.update()
        f.power = true
        f.devices = [f.a, f.b]
        f.menu.update()
        #expect(f.menu.action(for: f.a) == .check)
        f.menu.changeConnection(.init(id: "A", connect: true))
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}

@Test @MainActor func delayedTimerCannotPermitExpiredProbeOrExpiredConnectClick() throws {
    let f = ReachabilityFixture()
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "A")
    let first = try #require(f.reads.first)
    f.now += f.timeout
    first.reply(true)
    #expect(f.menu.action(for: f.a) == .check)
    f.menu.checkAvailability(id: "A")
    let current = try #require(f.reads.last)
    current.reply(true)
    #expect(f.menu.action(for: f.a) == .connect)
    f.now += f.lifetime
    #expect(f.menu.action(for: f.a) == .check)
    f.menu.changeConnection(.init(id: "A", connect: true))
    #expect(f.opened.isEmpty)
}

@Test @MainActor func menuDeadlineCancelsAnUnansweredCheckWithoutRetry() async throws {
    let f = ReachabilityFixture()
    f.timeout = .milliseconds(5)
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "A")
    let read = try #require(f.reads.first)
    for _ in 0..<100 where f.availability.checking { try await Task.sleep(for: .milliseconds(5)) }
    #expect(!f.availability.checking && read.work.isCancelled)
    read.reply(true)
    #expect(f.menu.action(for: f.a) == .check)
    #expect(f.reads.count == 1 && f.opened.isEmpty)
}

@Test @MainActor func menuReplyAutomaticallyDisappearsWithoutRefreshOrAnotherRadioRead() async throws {
    let f = ReachabilityFixture()
    f.lifetime = .milliseconds(5)
    f.menu.panelDidOpen()
    f.menu.checkAvailability(id: "B")
    let read = try #require(f.reads.first)
    read.reply(true)
    for _ in 0..<100 where f.availability.id != nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(f.availability.id == nil)
    #expect(f.menu.action(for: f.b) == .check)
    #expect(f.reads.count == 1 && f.opened.isEmpty)
}

@Test @MainActor func staleResponseRevalidatesPowerAndPairedTargetBeforeShowingConnect() throws {
    let f = ReachabilityFixture()
    for event in 0..<4 {
        f.devices = [f.a, f.b]
        f.power = true
        f.menu.panelDidOpen()
        f.menu.checkAvailability(id: "A")
        let current = try #require(f.reads.last)
        switch event {
        case 0: f.power = false
        case 1: f.devices = [f.b]
        case 2: f.devices = [f.a, .init(id: "A", name: f.a.name, connected: true, supported: true)]
        default: f.devices = [.init(id: "A", name: f.a.name, connected: false, supported: false)]
        }
        // No intervening refresh or notification; the completion must re-read.
        current.reply(true)
        #expect(f.menu.action(for: f.a) != .connect)
        f.menu.changeConnection(.init(id: "A", connect: true))
    }
    #expect(f.opened.isEmpty && f.closed.isEmpty)
}
