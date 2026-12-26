import AppKit
import Carbon
import Observation

@MainActor
@Observable
final class GlobalShortcuts {
    enum Issue: Equatable {
        case invalid, unavailable, standardCommand, duplicate(ShortcutAction)

        var message: String {
            switch self {
            case .invalid: tr("Use Control, Option, or Command plus a character key.")
            case .standardCommand: tr("Choose another combination to keep this standard shortcut available.")
            case .unavailable: tr("That shortcut is unavailable. Try a different combination.")
            case .duplicate(let other): tr("Already used for “%@”.", other.title)
            }
        }
    }

    private let registrar: ShortcutRegistering
    private let defaults: UserDefaults
    private var bindings: [ShortcutAction: ShortcutKey] = [:]
    private var registered: Set<ShortcutAction> = []
    private var held: Set<ShortcutAction> = []
    private var powerAvailable = false
    private(set) var isReady = false
    private(set) var recording: ShortcutAction?
    private(set) var issues: [ShortcutAction: Issue] = [:]
    var onPress: ((ShortcutAction) -> Void)?

    init(registrar: ShortcutRegistering, defaults: UserDefaults = .standard) {
        self.registrar = registrar; self.defaults = defaults
    }

    // A saved binding can be temporarily unavailable (e.g. power control is off).
    var configuredCount: Int { bindings.count }

    func key(for action: ShortcutAction) -> ShortcutKey? { bindings[action] }
    func start(powerAvailable: Bool) {
        guard !isReady else { setPowerAvailable(powerAvailable); return }
        self.powerAvailable = powerAvailable
        bindings.removeAll(); issues.removeAll()
        for action in ShortcutAction.allCases {
            if let data = defaults.data(forKey: action.defaultsKey),
               let saved = try? JSONDecoder().decode(ShortcutKey.self, from: data), saved.isValid {
                bindings[action] = saved
            }
        }
        isReady = registrar.start { [weak self] in self?.handle($0, pressed: $1) }
        restore()
    }

    func stop() {
        registrar.stop()
        registered.removeAll(); held.removeAll(); recording = nil; isReady = false
    }

    func setPowerAvailable(_ available: Bool) {
        guard powerAvailable != available else { return }
        powerAvailable = available
        if !available {
            for action in ShortcutAction.allCases where action.isPowerAction {
                unregister(action); issues.removeValue(forKey: action)
            }
        }
        restore()
    }

    func beginRecording(_ action: ShortcutAction) {
        guard isReady else { return }
        // Release our combinations during capture, so choosing another action's
        // shortcut is reported in this row rather than firing a global command.
        for action in ShortcutAction.allCases { unregister(action) }
        if let previous = recording { issues.removeValue(forKey: previous) }
        recording = action
        issues.removeValue(forKey: action)
    }

    func cancelRecording() {
        guard let action = recording else { return }
        recording = nil
        issues.removeValue(forKey: action)
        restore()
    }

    func clear(_ action: ShortcutAction) {
        unregister(action)
        if recording == action { recording = nil }
        issues.removeValue(forKey: action)
        bindings.removeValue(forKey: action)
        defaults.removeObject(forKey: action.defaultsKey)
        restore()
    }

    func capture(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let action = recording else { return false }
        if event.isARepeat { return true }
        if event.keyCode == UInt16(kVK_Escape) { cancelRecording(); return true }
        guard let key = ShortcutKey(event: event) else { issues[action] = .invalid; return true }
        assign(key, to: action)
        return true
    }

    /// A failed registration never overwrites the saved binding. Cancel restores it.
    private func assign(_ candidate: ShortcutKey, to action: ShortcutAction) {
        if candidate.isStandardCommand && bindings[action]?.matches(candidate) != true {
            issues[action] = .standardCommand; return
        }
        if let other = ShortcutAction.allCases.first(where: { $0 != action && bindings[$0]?.matches(candidate) == true }) {
            issues[action] = .duplicate(other); return
        }
        guard let data = try? JSONEncoder().encode(candidate), registrar.register(candidate, for: action) else {
            issues[action] = .unavailable; return
        }
        registered.insert(action)
        bindings[action] = candidate
        defaults.set(data, forKey: action.defaultsKey)
        recording = nil
        issues.removeValue(forKey: action)
        if action.isPowerAction && !powerAvailable { unregister(action) }
        else { held.insert(action) } // the capturing key-down must not execute the newly assigned action.
        restore()
    }

    func releaseRecordingKey(_ event: NSEvent) {
        guard event.type == .keyUp else { return }
        held = held.filter { bindings[$0]?.keyCode != UInt32(event.keyCode) }
    }

    private func handle(_ action: ShortcutAction, pressed: Bool) {
        guard pressed else { held.remove(action); return }
        guard recording == nil, registered.contains(action), held.insert(action).inserted else { return }
        onPress?(action)
    }

    private func unregister(_ action: ShortcutAction) {
        if registered.remove(action) != nil { registrar.unregister(action) }
        held.remove(action)
    }

    private func restore() {
        guard isReady, recording == nil else { return }
        for action in ShortcutAction.allCases {
            guard !registered.contains(action), !action.isPowerAction || powerAvailable, let key = bindings[action] else { continue }
            if let other = ShortcutAction.allCases.first(where: { registered.contains($0) && bindings[$0]?.matches(key) == true }) {
                issues[action] = .duplicate(other)
            } else if registrar.register(key, for: action) {
                registered.insert(action); issues.removeValue(forKey: action)
            } else {
                issues[action] = .unavailable
            }
        }
    }
}
