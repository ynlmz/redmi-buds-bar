#if DEBUG  // SimulatedEarbuds is not part of release builds.
import BudsProtocol
import Foundation
import Testing
@testable import RedmiBudsBar

/// Whole user flows through the real view model, session, and frame codec. No hardware and no waiting.
@Suite @MainActor struct SimulatedEarbudsTests {
    private static func connected(_ hardware: SimulatedEarbuds.Hardware = .init()) -> (SimulatedEarbuds, BudsViewModel) {
        let earbuds = SimulatedEarbuds(hardware)
        let model = earbuds.makeModel()
        earbuds.connect()
        return (earbuds, model)
    }

    @Test(arguments: ["Redmi Buds 6 Lite", "REDMI Buds 8", "Redmi Buds 5 Pro"])
    func handshakeReportsEveryControlTheModelOffers(name: String) {
        var hardware = SimulatedEarbuds.Hardware()
        hardware.name = name
        let (earbuds, model) = Self.connected(hardware)
        model.refresh()
        earbuds.deliver()
        #expect(model.connection == .connected)
        #expect(model.budsModel.displayName == name)
        #expect(model.state.battery.case?.percent == 90)
        #expect(model.state.noiseMode == .noiseCancelling)
        #expect(model.state.equalizerPreset == .standard)
        #expect(model.state.gestures.count == TapType.allCases.count)
        #expect(model.state.autoAnswer == false)
    }

    @Test func noiseModeStaysPendingUntilTheEarbudsConfirmIt() {
        let (earbuds, model) = Self.connected()
        model.setNoiseMode(.transparency)
        #expect(model.noiseModeChange.pending == .transparency)
        #expect(model.state.noiseMode == .noiseCancelling)
        earbuds.deliver()
        #expect(model.noiseModeChange == .idle)
        #expect(model.state.noiseMode == .transparency)
    }

    @Test func rapidEqualizerChoicesEndOnTheLastOne() {
        let (earbuds, model) = Self.connected()
        model.setEqualizerPreset(.bass)
        model.applyCustomPreset(.rock)
        model.applyCustomPreset(.night)
        #expect(model.equalizerApplyingTitle != nil)
        earbuds.deliver()
        #expect(model.equalizerApplyingTitle == nil && !model.equalizerChangeFailed)
        #expect(model.state.equalizerPreset == .custom)
        #expect(model.state.equalizerCurve == CustomEqualizerPreset.night.curve)
        #expect(earbuds.hardware.config[.equalizerPreset] == [EqualizerPreset.custom.rawValue])
    }

    @Test func endedControlSessionDiscardsALiveEqualizerEditButKeepsACopy() throws {
        let suite = "live-draft-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for isLive in [true, false] {
            let (earbuds, model) = Self.connected()
            let workspace = EqualizerWorkspace(defaults: defaults)
            var ended = 0
            model.controlSessionDidEnd = { ended += 1; workspace.discardLiveDraft() }
            workspace.draft = .init(title: "Rock", suggestedName: "",
                                    session: .init(original: .custom(CustomEqualizerPreset.rock.curve), isLive: isLive))
            model.refresh()
            earbuds.deliver()
            #expect(ended == 0 && workspace.draft != nil)
            model.pauseAutomaticReconnect(id: "simulated")
            #expect(ended == 1 && (workspace.draft == nil) == isLive)
        }
    }

    @Test func editedEqualizerIsActiveOnlyWhileTheEarbudsReportIt() {
        var hardware = SimulatedEarbuds.Hardware()
        hardware.name = "REDMI Buds 8"
        let (earbuds, model) = Self.connected(hardware)
        let edited = EqualizerEditingSession.Target.custom(CustomEqualizerPreset.night.curve)
        #expect(!edited.isActive(in: model.state))
        model.applyCustomCurve(CustomEqualizerPreset.night.curve)
        earbuds.deliver()
        #expect(edited.isActive(in: model.state))
        model.setEqualizerPreset(.voice) // stands in for a change made on the phone
        earbuds.deliver()
        #expect(!edited.isActive(in: model.state))
        #expect(EqualizerEditingSession.Target.firmware(.voice).isActive(in: model.state))
    }

    @Test func gestureChangeKeepsTheOtherEarbudsAssignment() throws {
        let (earbuds, model) = Self.connected()
        model.refresh()
        earbuds.deliver()
        model.setGesture(tap: .double, position: .left, action: GestureAction.volumeUp.rawValue)
        earbuds.deliver()
        let double = try #require(model.state.gestures.first { $0.tap == .double })
        #expect(double.left == GestureAction.volumeUp.rawValue)
        #expect(double.right == GestureAction.nextTrack.rawValue)
    }
}
#endif
