import BudsProtocol
import Foundation
import Testing
@testable import RedmiBudsBar

@Suite @MainActor struct EqualizerWorkspaceTests {
    private let suite = "equalizer-workspace-" + UUID().uuidString
    private let defaults: UserDefaults
    private let bass = CustomEqualizerPreset.bassBoost.curve
    private let mine = EqualizerCurve(gains: [1, 2, 3, 2, 1, 0, -1, -2, -3, -2])!

    init() { defaults = UserDefaults(suiteName: suite)! }
    private func cleanup() { defaults.removePersistentDomain(forName: suite) }

    @Test func savedPresetsSurviveARestart() {
        defer { cleanup() }
        let workspace = EqualizerWorkspace(defaults: defaults)
        #expect(workspace.save("  Train ", curve: mine) == nil)
        #expect(workspace.save("train", curve: bass) == tr("A preset with that name already exists."))
        #expect(workspace.save("   ", curve: bass) == tr("Enter a name from 1 to 40 characters."))
        let restarted = EqualizerWorkspace(defaults: defaults)
        #expect(restarted.library.presets.map(\.name) == ["Train"])
        #expect(restarted.library.presets.first?.curve == mine)
    }

    @Test func undoRestoresTheDeletedPresetInItsPlace() throws {
        defer { cleanup() }
        let workspace = EqualizerWorkspace(defaults: defaults)
        for name in ["One", "Two", "Three"] { #expect(workspace.save(name, curve: mine) == nil) }
        let before = workspace.library
        workspace.delete(try #require(before.presets.dropFirst().first))
        #expect(workspace.library.presets.map(\.name) == ["One", "Three"])
        #expect(workspace.lastDeletion?.name == "Two")
        workspace.undoDeletion()
        #expect(workspace.library == before && workspace.lastDeletion == nil)
        #expect(EqualizerWorkspace(defaults: defaults).library == before)
    }

    /// Undo restores a snapshot, so a preset saved in between must not be lost to it.
    @Test func savingAfterADeletionEndsTheUndo() throws {
        defer { cleanup() }
        let workspace = EqualizerWorkspace(defaults: defaults)
        #expect(workspace.save("Old", curve: mine) == nil)
        workspace.delete(try #require(workspace.library.presets.first))
        #expect(workspace.save("New", curve: bass) == nil)
        workspace.undoDeletion()
        #expect(workspace.library.presets.map(\.name) == ["New"])
    }

    @Test func unreadableLibraryIsNeverOverwritten() {
        defer { cleanup() }
        let unreadable = Data("{\"version\":9}".utf8)
        defaults.set(unreadable, forKey: EqualizerWorkspace.defaultsKey)
        let workspace = EqualizerWorkspace(defaults: defaults)
        #expect(workspace.library.presets.isEmpty)
        #expect(workspace.save("New", curve: mine) == tr("Couldn’t save the preset."))
        #expect(defaults.data(forKey: EqualizerWorkspace.defaultsKey) == unreadable)
    }

    @Test func activeEqualizerNamesWhatTheEarbudsReport() throws {
        var library = EqualizerPresetLibrary()
        let saved = try library.save("Train", curve: mine)
        func active(_ preset: EqualizerPreset?, _ curve: EqualizerCurve? = nil) -> ActiveEqualizer {
            var state = DeviceState()
            state.equalizerPreset = preset
            state.equalizerCurve = curve
            return ActiveEqualizer(state: state, library: library, preferredPersonalID: nil)
        }
        #expect(active(nil).title == nil && active(nil).editTarget == nil)
        #expect(active(.voice).title == EqualizerPreset.voice.title && active(.voice).editTarget == .firmware(.voice))
        // A firmware preset hides the custom curve that the earbuds still remember.
        #expect(active(.voice, mine).curve == nil)
        #expect(active(.custom, bass).app == .bassBoost)
        #expect(active(.custom, mine).title == "Train" && active(.custom, mine).editTarget == .saved(saved))
        #expect(active(.custom, .flat.settingGain(2, at: 0)).title == tr("Custom EQ"))
        #expect(active(.custom).editTarget == nil)  // the original must be known before live editing
    }

    @Test(arguments: [CGFloat(0), 8]) func plotMapsEveryGainThereAndBack(inset: CGFloat) {
        let plot = EqualizerPlot(size: CGSize(width: 300, height: 120), inset: inset)
        for gain in EqualizerCurve.gainRange { #expect(plot.gain(atY: plot.y(Double(gain))) == gain) }
        #expect(plot.gain(atY: -500) == EqualizerCurve.gainRange.upperBound)
        #expect(plot.gain(atY: 500) == EqualizerCurve.gainRange.lowerBound)
    }
}
