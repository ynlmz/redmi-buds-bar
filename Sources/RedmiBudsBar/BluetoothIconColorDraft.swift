import Foundation

extension BluetoothIconRGB {
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.first == "#" { value.removeFirst() }
        guard value.utf8.count == 6, value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let bits = UInt32(value, radix: 16) else { return nil }
        self.init(red: UInt8((bits >> 16) & 255), green: UInt8((bits >> 8) & 255), blue: UInt8(bits & 255))
    }

    var hex: String { String(format: "#%02X%02X%02X", Int(red), Int(green), Int(blue)) }
}

/// One full hue turn across; white to saturated color to black downwards.
/// The sRGB selection function also paints the plane, so the two stay aligned.
struct BluetoothIconPlanePoint: Equatable {
    let hue: Double
    let lightness: Double

    init(hue: Double, lightness: Double) {
        self.hue = Self.unit(hue)
        self.lightness = Self.unit(lightness)
    }

    init?(location: CGPoint, size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              location.x.isFinite, location.y.isFinite else { return nil }
        self.init(hue: location.x / size.width, lightness: 1 - location.y / size.height)
    }

    init(projecting rgb: BluetoothIconRGB, keepingHue: Double = 0) {
        let r = Double(rgb.red) / 255, g = Double(rgb.green) / 255, b = Double(rgb.blue) / 255
        let upper = max(r, g, b), lower = min(r, g, b)
        let delta = upper - lower
        let lightness = (upper + lower) / 2
        guard delta > 0 else { self.init(hue: keepingHue, lightness: lightness); return }
        let turns: Double
        if upper == r { turns = (g - b) / delta }
        else if upper == g { turns = 2 + (b - r) / delta }
        else { turns = 4 + (r - g) / delta }
        let hue = (turns + (turns < 0 ? 6 : 0)) / 6
        self.init(hue: hue == 0 && keepingHue > 0.5 ? 1 : hue, lightness: lightness)
    }

    func location(in size: CGSize) -> CGPoint {
        CGPoint(x: hue * size.width, y: (1 - lightness) * size.height)
    }

    func offset(hue x: Double = 0, lightness y: Double = 0) -> Self {
        Self(hue: hue + x, lightness: lightness + y)
    }

    var rgb: BluetoothIconRGB {
        let angle = hue == 1 ? 0 : hue * 6
        let sector = Int(angle)
        let fraction = angle - Double(sector)
        let atMidpoint: (Double, Double, Double)
        switch sector {
        case 0: atMidpoint = (1, fraction, 0)
        case 1: atMidpoint = (1 - fraction, 1, 0)
        case 2: atMidpoint = (0, 1, fraction)
        case 3: atMidpoint = (0, 1 - fraction, 1)
        case 4: atMidpoint = (fraction, 0, 1)
        default: atMidpoint = (1, 0, 1 - fraction)
        }
        func channel(_ value: Double) -> UInt8 {
            let result = lightness < 0.5 ? value * lightness * 2 : value + (1 - value) * (lightness * 2 - 1)
            return UInt8((Self.unit(result) * 255).rounded())
        }
        return .init(red: channel(atMidpoint.0), green: channel(atMidpoint.1), blue: channel(atMidpoint.2))
    }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}

/// HEX can specify colors of any saturation. Keep that exact color in the
/// draft, even though the two-axis plane can only project its hue/lightness.
struct BluetoothIconColorDraft {
    private(set) var point: BluetoothIconPlanePoint
    private(set) var rgb: BluetoothIconRGB
    private(set) var hex: String
    var isValidHex: Bool { BluetoothIconRGB(hex: hex) != nil }

    init(rgb: BluetoothIconRGB) {
        point = BluetoothIconPlanePoint(projecting: rgb)
        self.rgb = rgb
        hex = rgb.hex
    }

    mutating func typeHex(_ text: String) -> BluetoothIconRGB? {
        let bounded = String(text.prefix(24))
        hex = bounded
        guard let rgb = BluetoothIconRGB(hex: bounded) else { return nil }
        point = BluetoothIconPlanePoint(projecting: rgb, keepingHue: point.hue)
        self.rgb = rgb
        return rgb
    }

    /// The exact color survives opening/focusing the plane. Deliberate movement chooses its gamut.
    mutating func move(to next: BluetoothIconPlanePoint) -> BluetoothIconRGB {
        if next != point {
            point = next
            rgb = next.rgb
        }
        hex = rgb.hex
        return rgb
    }
}
