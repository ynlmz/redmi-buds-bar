import BudsProtocol
import Foundation
import Observation

@MainActor
@Observable
final class NoiseShortcutPreferences {
    static let defaultsKey = "noiseShortcutPair"

    private let defaults: UserDefaults
    private(set) var pair: NoiseShortcutPair

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.pair = defaults.string(forKey: Self.defaultsKey).flatMap(NoiseShortcutPair.init(rawValue:)) ?? .default
    }

    func select(_ pair: NoiseShortcutPair, supportedModes: [AmbientSoundMode]) {
        guard pair != self.pair, pair.isSupported(by: supportedModes) else { return }
        self.pair = pair
        defaults.set(pair.rawValue, forKey: Self.defaultsKey)
    }
}
