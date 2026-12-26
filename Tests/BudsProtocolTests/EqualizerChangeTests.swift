import Foundation
import Testing
@testable import BudsProtocol

@Suite struct EqualizerChangeTests {
    private let model = BudsModel.resolve(name: "Redmi Buds 6 Lite").id
    private let rock = CustomEqualizerPreset.rock.curve
    private let pop = CustomEqualizerPreset.pop.curve

    private func readback(_ curve: EqualizerCurve) -> BudsEvent {
        .equalizerReadback([.equalizerPreset(.custom), .equalizerCurve(levels: curve.gains.map(EqualizerCurve.levelCode))])
    }

    @Test func onlyTheNewestOfSeveralChoicesFollowsTheOneInFlight() {
        var change = EqualizerChange()
        var state = DeviceState()
        #expect(change.request(.firmware(.bass), current: state) == .firmware(.bass))
        #expect(change.request(.firmware(.voice), current: state) == nil)
        #expect(change.request(.curve(rock), current: state) == nil)
        #expect(change.latest == .curve(rock))
        #expect(change.takeQueued() == nil, "The queue waits for the readback")

        #expect(change.apply(.equalizerReadback([.equalizerPreset(.bass)]), to: &state, model: model))
        #expect(state.equalizerPreset == .bass)
        #expect(change.takeQueued() == .curve(rock))
        #expect(change.takeQueued() == nil)
    }

    @Test func choosingThePendingEqualizerAgainDropsTheQueuedOne() {
        var change = EqualizerChange()
        _ = change.request(.firmware(.bass), current: DeviceState())
        _ = change.request(.firmware(.voice), current: DeviceState())
        _ = change.request(.firmware(.bass), current: DeviceState())
        #expect(change.queued == nil)
        #expect(change.latest == .firmware(.bass))
    }

    @Test func anActiveEqualizerIsNotWrittenAgainUnlessTheLastChangeFailed() {
        var change = EqualizerChange()
        var state = DeviceState()
        state.equalizerPreset = .bass
        #expect(change.request(.firmware(.bass), current: state) == nil)
        #expect(change.pending == nil)

        #expect(change.request(.firmware(.voice), current: state) != nil)
        change.fail()
        #expect(change.failed)
        #expect(change.request(.firmware(.bass), current: state) == .firmware(.bass))
        #expect(!change.failed)
    }

    @Test func aMismatchedReadbackDoesNotConfirmOrLeakIntoState() {
        var change = EqualizerChange()
        var state = DeviceState()
        state.equalizerPreset = .standard
        _ = change.request(.curve(rock), current: state)
        #expect(!change.apply(readback(pop), to: &state, model: model))
        #expect(state.equalizerPreset == .standard)
        #expect(state.equalizerCurve == nil)
        #expect(change.pending == .curve(rock))
    }

    @Test func thePersonalPresetIsRememberedUntilTheCurveChangesElsewhere() throws {
        var library = EqualizerPresetLibrary()
        let mine = try library.save("Mine", curve: rock)
        var change = EqualizerChange()
        var state = DeviceState()
        _ = change.request(.curve(rock, personal: mine), current: state)
        #expect(change.confirmedPersonalID == nil)
        #expect(change.apply(readback(rock), to: &state, model: model))
        #expect(change.confirmedPersonalID == mine.id)

        _ = change.apply(.status([.noiseMode(.off)]), to: &state, model: model)
        #expect(change.confirmedPersonalID == mine.id, "Unrelated reports keep it")
        _ = change.apply(.config([.equalizerCurve(levels: pop.gains.map(EqualizerCurve.levelCode))]), to: &state, model: model)
        #expect(change.confirmedPersonalID == nil)
    }

    @Test func unsolicitedReportsWaitWhileAChangeIsInFlightAndClearAnOldFailure() {
        var change = EqualizerChange()
        var state = DeviceState()
        state.equalizerPreset = .standard
        _ = change.request(.firmware(.bass), current: state)
        _ = change.apply(.config([.equalizerPreset(.voice)]), to: &state, model: model)
        #expect(state.equalizerPreset == .standard)

        change.fail()
        _ = change.apply(.config([.equalizerPreset(.voice)]), to: &state, model: model)
        #expect(state.equalizerPreset == .voice)
        #expect(!change.failed)
    }
}
