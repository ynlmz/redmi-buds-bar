import SwiftUI
import Testing
@testable import RedmiBudsBar

private func state(_ observed: Bool?, available: Bool = true, powerPending: Bool = false,
                   devicePending: Bool = false) -> BluetoothPanelPowerState {
    .init(observed: observed, available: available, powerPending: powerPending, devicePending: devicePending)
}

@Test func switchNeverOptimisticallyChangesAndOffRequiresConfirmation() {
    var intent = BluetoothPanelPowerIntent()
    let on = state(true)
    #expect(intent.select(false, state: on) == nil)
    #expect(intent.confirmsOff && on.observed == true)
    intent.cancel()
    #expect(!intent.confirmsOff && intent.confirm(state: on) == nil && on.observed == true)
    _ = intent.select(false, state: on)
    #expect(intent.confirm(state: on) == false && !intent.confirmsOff)
    #expect(intent.select(true, state: state(false)) == true)
}

@Test func unavailablePendingAndChangedPowerCannotSendARequest() {
    var intent = BluetoothPanelPowerIntent()
    for unavailable in [state(nil), state(true, available: false)] {
        #expect(!unavailable.showsSwitch && intent.select(false, state: unavailable) == nil)
    }
    for pending in [state(true, powerPending: true), state(true, devicePending: true)] {
        #expect(pending.showsSwitch && intent.select(false, state: pending) == nil)
    }
    _ = intent.select(false, state: state(true))
    #expect(intent.confirm(state: state(false)) == nil && !intent.confirmsOff)
}

@Test @MainActor func nativeBluetoothPowerSwitchRendersInPanelHeader() throws {
    for appearance in [ColorScheme.light, .dark] {
        for sample in [state(true), state(false), state(nil), state(true, powerPending: true)] {
            let view = HStack {
                Text("Bluetooth").font(.title3.weight(.semibold))
                Spacer()
                BluetoothPanelPowerSwitch(state: sample, confirmingOff: false) { _ in }
            }
            .padding(15).frame(width: Theme.panelWidth).environment(\.colorScheme, appearance)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(CGFloat(image.width) == Theme.panelWidth)
            #expect(image.height < 60)
        }
    }
}
