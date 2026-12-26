import AppKit
import BudsProtocol
import SwiftUI
import Testing
@testable import RedmiBudsBar

/// The real view model, workspace event names, protocol decoder and deadlines;
/// no system Bluetooth calls, user switching or elapsed-time sleeps.
@MainActor private final class LoginSession {
    let center = NotificationCenter()
    let clock = ManualClock()
    let transport = RFCOMMTransport()
    var foreground: Bool
    var paired = true
    var linked = true
    var deviceID = "buds"
    var alerts: [LowBatteryNotifier.Alert] = []
    var onOpen: (() -> Void)?
    var onRelease: (() -> Void)?
    var opens = 0, releases = 0, inventories = 0
    var frames: [[UInt8]] = []
    var writes: Int { frames.count }
    var connections: [() -> Void] = []
    var disconnects: [(String) -> Void] = []
    var removedConnect = 0, removedDisconnect = 0

    init(foreground: Bool = true) { self.foreground = foreground }

    lazy var model: BudsViewModel = {
        let environment = EarbudControlEnvironment(
            schedule: clock.schedule, workspace: center, isOnConsole: { [unowned self] in self.foreground },
            observeConnect: { [unowned self] callback in
                self.connections.append(callback)
                return { [unowned self] in self.removedConnect += 1 }
            },
            paired: { [unowned self] in
                self.inventories += 1
                guard self.paired else { return [] }
                let candidate = DeviceCandidate(id: self.deviceID, name: "Redmi Buds 6 Lite", isConnected: self.linked)
                return [.init(candidate: candidate, isConnected: { [unowned self] in self.linked },
                              observeDisconnect: { [unowned self] callback in
                    self.disconnects.append(callback)
                    return { [unowned self] in self.removedDisconnect += 1 }
                }, open: { [unowned self] _ in self.opens += 1; self.onOpen?() })]
            },
            releaseChannel: { [unowned self] in self.releases += 1; self.onRelease?() })
        let lowBattery = LowBatteryNotifier(isEnabled: { true }) { [unowned self] in self.alerts.append($0) }
        return BudsViewModel(transport: transport, environment: environment, lowBattery: lowBattery) { [unowned self] frame in
            self.frames.append(frame); return true
        }
    }()

    func switchTo(_ active: Bool) {
        foreground = active
        center.post(name: active ? NSWorkspace.sessionDidBecomeActiveNotification :
                        NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    func wake() { center.post(name: NSWorkspace.didWakeNotification, object: nil) }
    var pending: [TimeInterval] { clock.jobs.filter { !$0.cancelled }.map(\.seconds) }
    func fire() { clock.jobs.first(where: { !$0.cancelled })?.fire() }
    func report(left: UInt8 = 85) {
        transport.onEvent?(.data(Message(type: .response, opcode: .getDeviceInfo, sequence: 0,
                                         payload: [4, 7, left, 86, 90]).encode()))
        transport.onEvent?(.data(Message(type: .response, opcode: .getDeviceRunInfo, sequence: 1,
                                         payload: [2, 9, AmbientSoundMode.off.rawValue]).encode()))
    }
}

@Suite @MainActor struct SessionHandoffTests {
    @Test func inactiveLaunchDoesNotTouchDevicesEvenOnWakeOrDelayedActivation() {
        let h = LoginSession(foreground: false)
        #expect(!h.model.sessionActive)
        h.wake()
        h.center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        h.model.reconnect()
        h.model.selectDevice("ignored")
        #expect(h.inventories == 0 && h.opens == 0 && h.connections.isEmpty && h.pending.isEmpty)
        h.switchTo(true)
        h.switchTo(true)
        #expect(h.opens == 1 && h.connections.count == 1 && h.model.connection == .connecting)
        h.model.stopBackgroundReconnects()
        h.switchTo(true)
        h.wake()
        #expect(h.opens == 1 && h.releases == 1 && h.pending.isEmpty)
    }

    @Test(arguments: [true, false])
    func twoAccountsAlternateTwentyTimesInEitherLaunchOrder(activeLaunchFirst: Bool) {
        let a = LoginSession(), b = LoginSession(foreground: false)
        var owner: String?
        for (id, h) in [("A", a), ("B", b)] {
            h.onOpen = { #expect(owner == nil); owner = id }
            h.onRelease = { #expect(owner == id); owner = nil }
        }
        let order = activeLaunchFirst ? [a, b] : [b, a]
        for h in order { _ = h.model }
        for i in 0..<20 {
            let (active, next) = i.isMultiple(of: 2) ? (a, b) : (b, a)
            active.report()
            #expect(active.model.connection == .connected && active.model.state.battery.left?.percent == 85)
            #expect(active.model.state.noiseMode == .off)
            active.model.setNoiseMode(.transparency)
            #expect(active.model.noiseModeChange.pending != nil)
            active.switchTo(false)
            #expect(owner == nil && active.model.state.battery.left == nil)
            #expect(active.model.noiseModeChange == .idle && active.pending.isEmpty)
            let writes = active.writes
            active.model.setNoiseMode(.transparency)
            active.model.refresh()
            #expect(active.writes == writes && active.linked)
            next.switchTo(true)
            #expect(owner == (i.isMultiple(of: 2) ? "B" : "A"))
        }
        #expect(a.opens == 11 && b.opens == 10)
        #expect(a.removedConnect == 10 && b.removedDisconnect == 10)
        a.model.stopBackgroundReconnects()
        b.model.stopBackgroundReconnects()
    }

    @Test func lateEventsFromThePreviousSessionCannotAffectCurrentAttempt() throws {
        let h = LoginSession()
        _ = h.model
        let stale = try #require(h.transport.onEvent)
        let oldTimeout = try #require(h.clock.jobs.first)
        h.switchTo(false)
        h.switchTo(true)
        let before = h.writes
        stale(.opened)
        stale(.data(Message(type: .earbudsRequest, opcode: .authConfirm, sequence: 0).encode()))
        stale(.closed)
        stale(.failed("stale"))
        h.linked = false
        h.disconnects[0]("buds")
        h.linked = true
        oldTimeout.fire()
        #expect(h.model.connection == .connecting && h.writes == before && h.releases == 1)
        h.report()
        #expect(h.model.connection == .connected && h.pending.isEmpty)
        h.switchTo(false)
        h.linked = false
        h.switchTo(true)
        h.connections[0]()
        #expect(h.pending == [15])
        h.connections.last?()
        #expect(h.pending == [2])
    }

    @Test func aBusyChannelRetriesOnlyOnceThenWaitsForAnExplicitRetry() {
        let h = LoginSession()
        _ = h.model
        h.transport.onEvent?(.failed("busy"))
        #expect(h.pending == [2] && h.model.connection == .controlsUnavailable)
        h.fire()
        #expect(h.opens == 2 && h.pending == [20])
        h.transport.onEvent?(.closed)
        for _ in 0..<10 { h.connections.last?(); h.fire() }
        #expect(h.model.connection == .controlsUnavailable && h.opens == 2 && h.pending.isEmpty)
        h.model.reconnect()
        #expect(h.opens == 3 && h.pending == [20])
        h.report()
        #expect(h.model.connection == .connected && h.pending.isEmpty && h.model.lastError == nil)
    }

    @Test func noDelegateResponseHasAFiniteBudgetAndCannotForceAnOfflineLink() {
        let h = LoginSession()
        _ = h.model
        h.fire(); h.fire(); h.fire()
        #expect(h.clock.jobs.map(\.seconds) == [20, 2, 20])
        #expect(h.model.connection == .controlsUnavailable && h.pending.isEmpty)
        h.linked = false
        h.model.reconnect()
        #expect(h.opens == 2 && h.model.connection == .disconnected)
        #expect(h.pending == [15])
    }

    @Test func foregroundArrivesBeforeOldOwnerReleases() {
        let a = LoginSession(), b = LoginSession(foreground: false)
        _ = a.model; _ = b.model
        a.report()
        b.switchTo(true)
        b.transport.onEvent?(.failed("occupied"))
        a.switchTo(false)
        b.fire()
        b.report()
        #expect(b.model.connection == .connected && b.opens == 2 && b.pending.isEmpty)
        #expect(a.releases == 1 && a.pending.isEmpty)
    }

    @Test func switchOutCancelsBusyRetryAndWakeRecoversAMissedTransition() {
        let h = LoginSession()
        _ = h.model
        h.transport.onEvent?(.failed("busy"))
        h.switchTo(false)
        h.clock.jobs.forEach { $0.fire() }
        h.connections.last?()
        h.wake()
        #expect(h.pending.isEmpty && h.opens == 1)
        h.foreground = true
        h.wake()
        h.report()
        #expect(h.opens == 2 && h.model.connection == .connected)
        h.foreground = false
        h.wake()
        #expect(!h.model.sessionActive && h.pending.isEmpty)
    }

    @Test func noPermissionOrOfflineDeviceDoesNotOpenOrPollFromTheBackground() {
        let h = LoginSession()
        h.paired = false
        #expect(h.model.connection == .deviceNotFound && h.opens == 0)
        h.paired = true; h.linked = false
        h.switchTo(false)
        h.switchTo(true)
        #expect(h.model.connection == .disconnected && h.opens == 0)
        h.linked = true
        h.connections.last?()
        h.switchTo(false)
        h.clock.jobs.forEach { $0.fire() }
        #expect(h.opens == 0 && h.pending.isEmpty)
        h.switchTo(true)
        h.report()
        h.linked = false
        h.disconnects.last?("buds")
        #expect(h.model.connection == .disconnected && h.pending == [15])
        h.linked = true
        h.connections.last?()
        h.fire()
        #expect(h.opens == 2 && h.model.connection == .connecting)
    }

    @Test func wakeChecksForALostBluetoothLinkWithoutStartingTwoHandshakes() {
        let h = LoginSession()
        _ = h.model
        h.wake()
        #expect(h.opens == 1 && h.pending == [20])
        h.report()
        h.transport.onEvent?(.closed)
        #expect(h.model.connection == .controlsUnavailable && h.pending == [2])
        h.linked = false
        h.wake()
        #expect(h.model.connection == .disconnected && h.pending == [15])
        h.clock.jobs.filter(\.cancelled).forEach { $0.fire() }
        #expect(h.opens == 1)
    }

    @Test func explicitDisconnectPreventsTheTimedRetryFromRacingTheUser() {
        let h = LoginSession()
        _ = h.model
        h.transport.onEvent?(.failed("busy"))
        h.model.pauseAutomaticReconnect(id: "buds")
        h.clock.jobs.forEach { $0.fire() }
        #expect(h.model.connection == .disconnected && h.opens == 1)
        h.model.resumeAutomaticReconnect(id: "buds")
        h.connections.last?()
        h.fire()
        h.report()
        #expect(h.model.connection == .connected && h.opens == 2)
    }

    @Test func earbudsThatComeBackOnTheirOwnRegainControlsAfterADisconnectFromTheApp() {
        let h = LoginSession()
        _ = h.model
        h.report()
        h.model.pauseAutomaticReconnect(id: "buds")
        h.linked = false
        // Another pair connecting says nothing about the one that was disconnected here.
        h.connections.last?()
        h.fire()
        #expect(h.model.connection == .disconnected && h.opens == 1)
        // Opening the case or using System Settings links them again.
        h.linked = true
        h.connections.last?()
        h.fire()
        h.report()
        #expect(h.opens == 2 && h.model.connection == .connected)
    }

    @Test func anotherPairChosenAutomaticallyHasItsOwnLowBatteryHistory() {
        let h = LoginSession()
        _ = h.model
        func reconnect(as id: String) {
            h.linked = false
            h.disconnects.last?(h.deviceID)
            #expect(h.model.connection == .disconnected)
            h.deviceID = id
            h.linked = true
            h.connections.last?()
            h.fire()
            h.report(left: 10)
            #expect(h.model.connection == .connected && h.model.selectedDeviceID == id)
        }
        h.report(left: 10)
        #expect(h.alerts.count == 1)
        reconnect(as: "buds") // the same discharge is not announced twice
        #expect(h.alerts.count == 1)
        reconnect(as: "other")
        #expect(h.alerts.count == 2)
    }

    @Test func locatingSoundStopsBeforeTheControlChannelIsReleased() {
        func stops(_ h: LoginSession) -> Int {
            let stop: [UInt8] = [4, 0, 9, 0, FindTarget.both.rawValue]
            var decoder = FrameDecoder()
            var messages: [Message] = []
            for frame in h.frames { messages += decoder.feed(frame) }
            return messages.filter { $0.opcode == .setConfig && $0.payload == stop }.count
        }
        let releases: [(LoginSession) -> Void] = [
            { $0.model.stopBackgroundReconnects() },
            { $0.switchTo(false) },
            { $0.model.pauseAutomaticReconnect(id: "buds") },
        ]
        for release in releases {
            let h = LoginSession()
            _ = h.model
            h.report()
            h.model.toggleFind(.left)
            let before = stops(h)
            h.onRelease = { #expect(stops(h) == before + 1) }
            release(h)
            #expect(h.releases == 1 && h.model.findingTarget == nil)
            #expect(h.model.commandError == nil)
        }
        let quiet = LoginSession()
        _ = quiet.model
        quiet.report()
        quiet.switchTo(false)
        #expect(stops(quiet) == 0)
    }

    @Test(requiresPanelRendering) func unavailablePanelFitsAllLocalesWithoutLiveHardware() throws {
        let h = LoginSession()
        _ = h.model
        h.transport.onEvent?(.failed("busy"))
        let localizer = Localizer.shared, prior = localizer.choice
        defer { localizer.choice = prior }
        let resources = try #require(Localizer.resourceBundle())
        for language in [Localizer.Choice.english, .turkish, .spanish] {
            localizer.choice = language
            let path = try #require(resources.path(forResource: language.rawValue, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            for key in ["Controls unavailable", "Bluetooth is connected, but earbud controls are unavailable.", "Try again"] {
                #expect(bundle.localizedString(forKey: key, value: "MISSING", table: nil) != "MISSING")
            }
            for scheme in [ColorScheme.light, .dark] {
                let panel = VStack(spacing: 12) {
                    PanelHeader(model: h.model, page: .controls, navigate: { _ in })
                    OfflinePage(model: h.model, openBluetoothSettings: {})
                }.padding(14).frame(width: Theme.panelWidth).fixedSize(horizontal: false, vertical: true)
                    .environment(\.colorScheme, scheme).environment(\.locale, localizer.locale)
                let image = try #require(ImageRenderer(content: panel).cgImage)
                #expect(image.width == Int(Theme.panelWidth) && image.height > 120 && image.height < 350)
            }
        }
    }
}
