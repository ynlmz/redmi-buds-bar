/// The keyboard shortcut advances through a fixed order, skipping modes that the
/// user didn't select or the current model doesn't provide.
public struct NoiseShortcutCycle: Equatable, Sendable {
    public static let order: [AmbientSoundMode] = [.noiseCancelling, .off, .transparency]
    public static let `default` = Self(legacyPair: .default)

    public let selectedModes: Set<AmbientSoundMode>

    public init?(selectedModes: Set<AmbientSoundMode>) {
        guard selectedModes.count >= 2, selectedModes.isSubset(of: Set(Self.order)) else { return nil }
        self.selectedModes = selectedModes
    }

    public init(legacyPair: NoiseShortcutPair) {
        selectedModes = [legacyPair.first, legacyPair.second]
    }

    public static func availableModes(supported: [AmbientSoundMode]) -> [AmbientSoundMode] {
        order.filter { supported.contains($0) }
    }

    public func activeModes(supported: [AmbientSoundMode]) -> [AmbientSoundMode] {
        Self.availableModes(supported: supported).filter { selectedModes.contains($0) }
    }

    /// Decide whether a checkbox can apply an edit, with the same guard used by
    /// the UI and by persistence. A stale UI cannot select an unsupported mode.
    public func setting(_ mode: AmbientSoundMode, selected: Bool, supported: [AmbientSoundMode]) -> Self? {
        guard Self.availableModes(supported: supported).contains(mode) else { return nil }
        var updated = Set(activeModes(supported: supported))
        guard updated.contains(mode) != selected else { return nil }
        if selected { updated.insert(mode) } else { updated.remove(mode) }
        return Self(selectedModes: updated)
    }

    /// Steps from a mode reported by the earbud, never from the last command.
    /// On entering from a supported but unchecked mode, preserve the original
    /// two-mode shortcut's entry behavior.
    public func nextMode(after current: AmbientSoundMode?, supported: [AmbientSoundMode]) -> AmbientSoundMode? {
        let active = activeModes(supported: supported)
        guard let current, supported.contains(current), active.count >= 2 else { return nil }
        if let index = active.firstIndex(of: current) { return active[(index + 1) % active.count] }
        if active == [.off, .transparency] { return .transparency }
        return active.first
    }
}
