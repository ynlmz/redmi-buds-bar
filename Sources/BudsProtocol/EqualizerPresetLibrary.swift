import Foundation

public struct SavedEqualizerPreset: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let curve: EqualizerCurve
}

/// Personal EQ presets live on the Mac. Only the selected curve is written to the earbuds.
public struct EqualizerPresetLibrary: Equatable, Sendable {
    public enum NameError: Error, Equatable {
        case invalid
        case alreadyUsed
    }

    public static let maximumNameLength = 40
    public private(set) var presets: [SavedEqualizerPreset] = []

    private struct Entry: Codable {
        let id: UUID
        let name: String
        let gains: [Int]
    }

    public init() {}

    public init(data: Data) throws {
        let records = try JSONDecoder().decode([Entry].self, from: data)
        for item in records {
            guard let name = try? Self.validName(item.name),
                  item.gains.allSatisfy(EqualizerCurve.gainRange.contains),
                  let curve = EqualizerCurve(gains: item.gains),
                  !presets.contains(where: { $0.id == item.id || Self.sameName($0.name, name) }) else { continue }
            presets.append(SavedEqualizerPreset(id: item.id, name: name, curve: curve))
        }
    }

    @discardableResult
    public mutating func save(_ name: String, curve: EqualizerCurve) throws -> SavedEqualizerPreset {
        let name = try Self.validName(name)
        guard !presets.contains(where: { Self.sameName($0.name, name) }) else { throw NameError.alreadyUsed }
        let preset = SavedEqualizerPreset(id: UUID(), name: name, curve: curve)
        presets.append(preset)
        return preset
    }

    public mutating func remove(_ id: SavedEqualizerPreset.ID) {
        presets.removeAll { $0.id == id }
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(presets.map { Entry(id: $0.id, name: $0.name, gains: $0.curve.gains) })
    }

    public func matching(_ curve: EqualizerCurve, preferredID: UUID?) -> SavedEqualizerPreset? {
        let matches = presets.filter { $0.curve == curve }
        if let preferredID, let preferred = matches.first(where: { $0.id == preferredID }) { return preferred }
        // An unlabelled device readback can't distinguish copies or a curve included with the app.
        guard matches.count == 1, CustomEqualizerPreset.matching(curve) == nil else { return nil }
        return matches.first
    }

    private static func validName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maximumNameLength,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { throw NameError.invalid }
        return name
    }

    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive]) == .orderedSame
    }
}
