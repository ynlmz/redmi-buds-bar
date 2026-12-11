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

/// HSV is an editing convenience only. Preferences stay in opaque 8-bit sRGB.
struct BluetoothIconHSV: Equatable {
    let hue: Double
    let saturation: Double
    let brightness: Double

    init(hue: Double, saturation: Double, brightness: Double) {
        func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
        self.hue = unit(hue)
        self.saturation = unit(saturation)
        self.brightness = unit(brightness)
    }

    init(rgb: BluetoothIconRGB, keepingHue: Double = 0) {
        let r = Double(rgb.red) / 255, g = Double(rgb.green) / 255, b = Double(rgb.blue) / 255
        let value = max(r, g, b), delta = value - min(r, g, b)
        guard delta > 0 else {
            self.init(hue: keepingHue, saturation: 0, brightness: value)
            return
        }
        let turns: Double
        if value == r { turns = (g - b) / delta }
        else if value == g { turns = 2 + (b - r) / delta }
        else { turns = 4 + (r - g) / delta }
        self.init(hue: (turns + (turns < 0 ? 6 : 0)) / 6, saturation: delta / value, brightness: value)
    }

    var rgb: BluetoothIconRGB {
        let angle = hue == 1 ? 0 : hue * 6
        let sector = Int(angle)
        let fraction = angle - Double(sector)
        let v = brightness, p = v * (1 - saturation)
        let q = v * (1 - saturation * fraction), t = v * (1 - saturation * (1 - fraction))
        func byte(_ value: Double) -> UInt8 { UInt8((value * 255).rounded()) }
        switch sector {
        case 0: return .init(red: byte(v), green: byte(t), blue: byte(p))
        case 1: return .init(red: byte(q), green: byte(v), blue: byte(p))
        case 2: return .init(red: byte(p), green: byte(v), blue: byte(t))
        case 3: return .init(red: byte(p), green: byte(q), blue: byte(v))
        case 4: return .init(red: byte(t), green: byte(p), blue: byte(v))
        default: return .init(red: byte(v), green: byte(p), blue: byte(q))
        }
    }
}

/// Keeps incomplete field input local. Only a complete hex value or a slider
/// change that produces a different RGB value is eligible for live application.
struct BluetoothIconColorDraft {
    enum Channel { case hue, saturation, brightness }
    private(set) var hsv: BluetoothIconHSV
    private(set) var hex: String
    var isValidHex: Bool { BluetoothIconRGB(hex: hex) != nil }

    init(rgb: BluetoothIconRGB) {
        hsv = BluetoothIconHSV(rgb: rgb)
        hex = rgb.hex
    }

    mutating func typeHex(_ text: String) -> BluetoothIconRGB? {
        let bounded = String(text.prefix(24))
        hex = bounded
        guard let rgb = BluetoothIconRGB(hex: bounded) else { return nil }
        hsv = BluetoothIconHSV(rgb: rgb, keepingHue: hsv.hue)
        return rgb
    }

    func value(for channel: Channel) -> Double {
        switch channel {
        case .hue: hsv.hue
        case .saturation: hsv.saturation
        case .brightness: hsv.brightness
        }
    }

    mutating func adjust(_ channel: Channel, to value: Double) -> BluetoothIconRGB? {
        let oldColor = hsv.rgb
        hsv = BluetoothIconHSV(hue: channel == .hue ? value : hsv.hue,
                              saturation: channel == .saturation ? value : hsv.saturation,
                              brightness: channel == .brightness ? value : hsv.brightness)
        let newColor = hsv.rgb
        hex = newColor.hex
        return newColor == oldColor ? nil : newColor
    }
}
