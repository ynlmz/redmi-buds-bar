import AppKit
import Observation

enum BluetoothIconState: String, CaseIterable, Identifiable {
    case connected, idle, poweredOff
    var id: Self { self }

    init?(powerOn: Bool?, hasConnectedBuds: Bool) {
        guard let powerOn else { return nil }
        self = !powerOn ? .poweredOff : hasConnectedBuds ? .connected : .idle
    }

    var title: String {
        switch self {
        case .connected: tr("Earbuds connected")
        case .idle: tr("Earbuds not connected")
        case .poweredOff: tr("Bluetooth off")
        }
    }
}

enum BluetoothIconStyle: String, CaseIterable, Codable, Identifiable {
    case system, colorful, custom
    var id: Self { self }

    var title: String {
        switch self {
        case .system: tr("System")
        case .colorful: tr("Colorful")
        case .custom: tr("Custom")
        }
    }
}

enum BluetoothIconSize: String, CaseIterable, Codable, Identifiable {
    case system, slightlyLarger, large
    var id: Self { self }

    var scale: CGFloat {
        switch self {
        case .system: 1
        case .slightlyLarger: 1.125
        case .large: 1.25
        }
    }

    var title: String {
        switch self {
        case .system: tr("System size")
        case .slightlyLarger: tr("Slightly larger")
        case .large: tr("Large")
        }
    }
}

enum BluetoothIconGlyph: String, CaseIterable, Codable, Hashable, Identifiable {
    case plain, dot, slash
    var id: Self { self }

    var title: String {
        switch self {
        case .plain: tr("Plain")
        case .dot: tr("Dotted")
        case .slash: tr("Slashed")
        }
    }
}

enum BluetoothIconPaletteColor: String, CaseIterable, Codable, Hashable {
    case system, green, blue, purple, orange, red, gray

    var title: String {
        switch self {
        case .system: tr("System")
        case .green: tr("Green")
        case .blue: tr("Blue")
        case .purple: tr("Purple")
        case .orange: tr("Orange")
        case .red: tr("Red")
        case .gray: tr("Gray")
        }
    }

    var nsColor: NSColor {
        switch self {
        case .system: .labelColor
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .orange: .systemOrange
        case .red: .systemRed
        case .gray: .systemGray
        }
    }
}

struct BluetoothIconRGB: Codable, Hashable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        guard channels.allSatisfy(\.isFinite) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
        self.init(red: byte(channels[0]), green: byte(channels[1]), blue: byte(channels[2]))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }
}

enum BluetoothIconInk: Codable, Hashable {
    case palette(BluetoothIconPaletteColor)
    case rgb(BluetoothIconRGB)

    var isTemplate: Bool { self == .palette(.system) }

    var title: String {
        switch self {
        case .palette(let color): color.title
        case .rgb: tr("Custom color")
        }
    }

    var nsColor: NSColor {
        switch self {
        case .palette(let color): color.nsColor
        case .rgb(let rgb): rgb.nsColor
        }
    }
}

struct BluetoothIconLook: Codable, Hashable {
    var glyph: BluetoothIconGlyph = .plain
    var ink: BluetoothIconInk = .palette(.system)
    private(set) var savedCustom: BluetoothIconRGB?

    init(glyph: BluetoothIconGlyph = .plain, ink: BluetoothIconInk = .palette(.system)) {
        self.glyph = glyph
        self.ink = ink
    }

    /// Older preferences stored the exact color only as the current ink.
    var customColor: BluetoothIconRGB? {
        if case .rgb(let rgb) = ink { return rgb }
        return savedCustom
    }

    mutating func setInk(_ value: BluetoothIconInk) {
        if case .rgb(let rgb) = value { savedCustom = rgb }
        else if case .rgb(let previous) = ink { savedCustom = previous }
        ink = value
    }

    mutating func resetInk(to value: BluetoothIconInk) {
        ink = value
        savedCustom = nil
    }
}

struct BluetoothIconLooks: Codable, Equatable {
    var connected: BluetoothIconLook
    var idle: BluetoothIconLook
    var poweredOff: BluetoothIconLook

    static let system = Self(connected: .init(), idle: .init(), poweredOff: .init(glyph: .slash))
    static let colorful = Self(connected: .init(ink: .palette(.green)), idle: .init(),
                               poweredOff: .init(glyph: .slash, ink: .palette(.gray)))

    subscript(state: BluetoothIconState) -> BluetoothIconLook {
        get {
            switch state {
            case .connected: connected
            case .idle: idle
            case .poweredOff: poweredOff
            }
        }
        set {
            switch state {
            case .connected: connected = newValue
            case .idle: idle = newValue
            case .poweredOff: poweredOff = newValue
            }
        }
    }
}

struct BluetoothIconAppearance: Codable, Equatable {
    var style = BluetoothIconStyle.system
    var size = BluetoothIconSize.system
    var custom: BluetoothIconLooks?

    static let `default` = Self()

    func look(for state: BluetoothIconState) -> BluetoothIconLook {
        switch style {
        case .system: BluetoothIconLooks.system[state]
        case .colorful: BluetoothIconLooks.colorful[state]
        case .custom: (custom ?? .colorful)[state]
        }
    }
}

/// Isolated display preferences. This object does not read or change the Bluetooth radio or battery preferences.
@MainActor
@Observable
final class BluetoothIconAppearanceStore {
    static let key = "bluetoothIconAppearance.v1"
    private let defaults: UserDefaults
    private(set) var value: BluetoothIconAppearance

    private struct ColorPreview: Equatable {
        let state: BluetoothIconState
        let rgb: BluetoothIconRGB
    }
    private var colorPreview: ColorPreview?
    @ObservationIgnored var onColorPreviewChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), data.count <= 4_096,
           let saved = try? JSONDecoder().decode(BluetoothIconAppearance.self, from: data) {
            value = saved
        } else {
            value = .default
        }
    }

    func selectStyle(_ style: BluetoothIconStyle) {
        cancelColorPreview()
        var next = value
        next.style = style
        if style == .custom, next.custom == nil { next.custom = .colorful }
        save(next)
    }

    func selectSize(_ size: BluetoothIconSize) {
        var next = value
        next.size = size
        save(next)
    }

    func setGlyph(_ glyph: BluetoothIconGlyph, for state: BluetoothIconState) {
        customize(state) { $0.glyph = glyph }
    }

    func setInk(_ ink: BluetoothIconInk, for state: BluetoothIconState) {
        customize(state) { $0.setInk(ink) }
        cancelColorPreview(for: state)
    }

    func resetInk(for state: BluetoothIconState) {
        customize(state) { $0.resetInk(to: BluetoothIconLooks.colorful[state].ink) }
        cancelColorPreview(for: state)
    }

    /// Rendering may read the in-memory drag color; persisted preferences never do.
    func displayedLook(for state: BluetoothIconState) -> BluetoothIconLook {
        var look = value.look(for: state)
        if value.style == .custom, let preview = colorPreview, preview.state == state {
            look.ink = .rgb(preview.rgb)
        }
        return look
    }

    func hasColorPreview(for state: BluetoothIconState) -> Bool { colorPreview?.state == state }

    func previewColor(_ rgb: BluetoothIconRGB, for state: BluetoothIconState) {
        guard value.style == .custom else { return }
        let next = ColorPreview(state: state, rgb: rgb)
        guard colorPreview != next, displayedLook(for: state).ink != .rgb(rgb) else { return }
        colorPreview = next
        onColorPreviewChange?()
    }

    func commitColorPreview(for state: BluetoothIconState) {
        guard let preview = colorPreview, preview.state == state else { return }
        setInk(.rgb(preview.rgb), for: state)
    }

    func cancelColorPreview(for state: BluetoothIconState? = nil) {
        guard let preview = colorPreview, state == nil || preview.state == state else { return }
        colorPreview = nil
        onColorPreviewChange?()
    }

    private func customize(_ state: BluetoothIconState, edit: (inout BluetoothIconLook) -> Void) {
        guard value.style == .custom else { return }
        var next = value
        var looks = value.custom ?? .colorful
        var look = looks[state]
        edit(&look)
        looks[state] = look
        next.custom = looks
        save(next)
    }

    func reset() {
        cancelColorPreview()
        if value != .default { value = .default }
        defaults.removeObject(forKey: Self.key)
    }

    private func save(_ next: BluetoothIconAppearance) {
        guard next != value, let data = try? JSONEncoder().encode(next) else { return }
        value = next
        defaults.set(data, forKey: Self.key)
    }
}
