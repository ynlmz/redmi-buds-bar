import SwiftUI
import Testing
@testable import RedmiBudsBar

private func state(_ observed: Bool?, available: Bool = true, optedIn: Bool = true, powerPending: Bool = false,
                   devicePending: Bool = false) -> BluetoothPanelPowerState {
    .init(observed: observed, optedIn: optedIn, helperAvailable: available, powerPending: powerPending, devicePending: devicePending)
}

@Test func switchSendsAnExplicitTargetWithoutChangingObservedState() {
    let on = state(true)
    #expect(on.request(for: false) == false && on.observed == true)
    #expect(on.request(for: true) == nil)
    #expect(state(false).request(for: true) == true)
}

@Test func unavailableOrPendingPowerCannotSendARequest() {
    for unavailable in [state(nil), state(true, available: false)] {
        #expect(!unavailable.showsSwitch && unavailable.request(for: false) == nil)
    }
    for pending in [state(true, powerPending: true), state(true, devicePending: true)] {
        #expect(pending.showsSwitch && pending.request(for: false) == nil)
    }
}

@Test @MainActor func explicitOffUsesRunnerOnlyOnceAndWaitsForRadioReadback() async throws {
    let power = BluetoothPowerControl()
    let on = state(true)
    var requests = [Bool]()
    let run: (Bool) async -> Bool = { requests.append($0); return true }
    let target = try #require(on.request(for: false) as Bool?)
    power.request(target, current: on.observed, permitted: true, run: run, readOnce: { nil })
    power.request(target, current: on.observed, permitted: true, run: run, readOnce: { nil })
    #expect(power.target == false && on.observed == true)
    let end = ContinuousClock.now.advanced(by: .seconds(1))
    while requests.isEmpty && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(3)) }
    #expect(requests == [false] && power.target == false)
    power.observe(false)
    while power.target != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(3)) }
    #expect(power.target == nil && power.failure == nil)
}

@Test func statusBadgeIsOnlyShownWhenPowerControlIsNotEnabled() {
    #expect(state(true, optedIn: false).presentation == .badge(true))
    #expect(state(false, optedIn: false).presentation == .badge(false))
    #expect(state(nil, optedIn: false).presentation == .badge(nil))
    #expect(state(true).presentation == .toggle)
    #expect(state(false).presentation == .toggle)
    #expect(state(nil).presentation == .indicator)
    #expect(state(true, available: false).presentation == .indicator)
    #expect(state(true, optedIn: false).request(for: false) == nil)
}

@Test(requiresPanelRendering) @MainActor func nativeBluetoothPowerSwitchRendersInPanelHeader() throws {
    for appearance in [ColorScheme.light, .dark] {
        for sample in [state(true), state(false), state(nil), state(true, powerPending: true), state(true, optedIn: false), state(false, optedIn: false), state(nil, optedIn: false), state(true, available: false)] {
            let view = HStack {
                Text("Bluetooth").font(.title3.weight(.semibold))
                Spacer()
                BluetoothPanelPowerSwitch(state: sample) { _ in }
            }
            .padding(15).frame(width: Theme.panelWidth).environment(\.colorScheme, appearance)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(CGFloat(image.width) == Theme.panelWidth)
            #expect(image.height < 60)
        }
    }
}
