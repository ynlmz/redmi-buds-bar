import BudsProtocol
import Foundation
import Observation

@MainActor
@Observable
final class NoiseShortcutPreferences {
    static let defaultsKey = "noiseShortcutCycle"
    static let legacyDefaultsKey = "noiseShortcutPair"

    private let defaults: UserDefaults
    private(set) var cycle: NoiseShortcutCycle

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Read through the 1.3.1 preference until an explicit edit. Leave the old
        // key and the separately stored keyboard binding untouched for rollback.
        self.cycle = Self.savedCycle(in: defaults)
            ?? defaults.string(forKey: Self.legacyDefaultsKey)
                .flatMap(NoiseShortcutPair.init(rawValue:))
                .map(NoiseShortcutCycle.init(legacyPair:))
            ?? .default
    }

    func setMode(_ mode: AmbientSoundMode, selected: Bool, supportedModes: [AmbientSoundMode]) {
        guard let updated = cycle.setting(mode, selected: selected, supported: supportedModes) else { return }
        cycle = updated
        defaults.set(NoiseShortcutCycle.order.filter { updated.selectedModes.contains($0) }
            .map { Int($0.rawValue) }, forKey: Self.defaultsKey)
    }

    private static func savedCycle(in defaults: UserDefaults) -> NoiseShortcutCycle? {
        guard let raw = defaults.array(forKey: Self.defaultsKey) as? [Int] else { return nil }
        let modes = Set(raw.compactMap { UInt8(exactly: $0).flatMap(AmbientSoundMode.init(rawValue:)) })
        guard raw.count == modes.count else { return nil }
        return NoiseShortcutCycle(selectedModes: modes)
    }
}
