import Foundation
import Observation

/// Store identity and a display fallback separately from the key bindings. Selecting a
/// target is a preference change, not a request to start a connection.
@MainActor
@Observable
final class DeviceShortcutTargets {
    struct Target: Codable, Equatable {
        let id: String
        let lastName: String
    }

    private let defaults: UserDefaults
    private var saved: [ShortcutAction: Target] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        for action in ShortcutAction.allCases where action.connectionIntent != nil {
            if let data = defaults.data(forKey: Self.key(action)),
               let target = try? JSONDecoder().decode(Target.self, from: data), !target.id.isEmpty {
                saved[action] = target
            }
        }
    }

    subscript(_ action: ShortcutAction) -> Target? { saved[action] }

    func choose(_ row: BluetoothMenuDevice?, for action: ShortcutAction) {
        guard action.connectionIntent != nil else { return }
        if let row {
            guard row.supported, !row.id.isEmpty else { return }
            let target = Target(id: row.id, lastName: row.name)
            guard let data = try? JSONEncoder().encode(target) else { return }
            defaults.set(data, forKey: Self.key(action))
            saved[action] = target
        } else {
            defaults.removeObject(forKey: Self.key(action))
            saved.removeValue(forKey: action)
        }
    }

    private static func key(_ action: ShortcutAction) -> String { action.defaultsKey + ".target" }
}

/// Filter to the same safe device classes as the Bluetooth panel. Display names
/// can collide or change; the small suffix is presentation only, never identity.
struct DeviceShortcutChoice: Identifiable, Equatable {
    let row: BluetoothMenuDevice
    let title: String
    var id: String { row.id }

    static func all(in devices: [BluetoothMenuDevice]) -> [Self] {
        let groups = BluetoothMenuDevice.groups(devices.filter(\.supported))
        let rows = (groups.connected + groups.paired).sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
        return rows.map { row in
            let namesakes = rows.filter { $0.name.localizedCaseInsensitiveCompare(row.name) == .orderedSame }
            guard namesakes.count > 1 else { return Self(row: row, title: row.name) }
            func suffix(_ id: String) -> String { String(id.filter(\.isHexDigit).suffix(4)).uppercased() }
            let ending = suffix(row.id)
            let collisions = namesakes.filter { suffix($0.id) == ending }
            let index = collisions.firstIndex(where: { $0.id == row.id }) ?? 0
            let label = row.name + " · " + ending + (collisions.count > 1 ? " (\(index + 1))" : "")
            return Self(row: row, title: label)
        }
    }
}
