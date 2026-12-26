import BudsProtocol
import Foundation
import Observation

/// Personal presets and the draft being edited. It outlives the page, so closing the panel or going
/// back never throws away unsaved edits, and presets are decoded once instead of on every redraw.
@MainActor
@Observable
final class EqualizerWorkspace {
    static let defaultsKey = "personalEQPresets"

    struct Draft {
        let title: String
        let suggestedName: String
        var session: EqualizerEditingSession
    }

    struct Deletion {
        let name: String
        fileprivate let previous: EqualizerPresetLibrary
    }

    private(set) var library = EqualizerPresetLibrary()
    var draft: Draft?
    private(set) var lastDeletion: Deletion?
    private let defaults: UserDefaults
    /// Never overwrite a stored library that could not be decoded.
    private let canWrite: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.defaultsKey), !data.isEmpty else {
            canWrite = true
            return
        }
        let stored = try? EqualizerPresetLibrary(data: data)
        canWrite = stored != nil
        library = stored ?? EqualizerPresetLibrary()
    }

    /// A live draft edits the earbuds it was opened on, and its original is theirs. It means nothing once
    /// their control session ends. A copy does not depend on them and stays. Returns whether one was dropped.
    @discardableResult
    func discardLiveDraft() -> Bool {
        guard draft?.session.isLive == true else { return false }
        draft = nil
        return true
    }

    /// Returns a message for the user if the preset could not be saved.
    func save(_ name: String, curve: EqualizerCurve) -> String? {
        do {
            var updated = library
            try updated.save(name, curve: curve)
            guard store(updated) else { return tr("Couldn’t save the preset.") }
            draft = nil
            return nil
        } catch EqualizerPresetLibrary.NameError.alreadyUsed {
            return tr("A preset with that name already exists.")
        } catch {
            return tr("Enter a name from 1 to 40 characters.")
        }
    }

    func delete(_ preset: SavedEqualizerPreset) {
        let previous = library
        var updated = library
        updated.remove(preset.id)
        if store(updated) { lastDeletion = Deletion(name: preset.name, previous: previous) }
    }

    func undoDeletion() {
        if let lastDeletion { _ = store(lastDeletion.previous) }
    }

    func forgetDeletion() { lastDeletion = nil }

    private func store(_ updated: EqualizerPresetLibrary) -> Bool {
        guard canWrite, let data = try? updated.encoded() else { return false }
        defaults.set(data, forKey: Self.defaultsKey)
        library = updated
        lastDeletion = nil
        return true
    }
}
