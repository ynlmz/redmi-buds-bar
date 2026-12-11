import AppKit
import Carbon

/// Stable identities for Carbon dispatch and preferences. The original noise key is
/// deliberately read and written in place, so updates, clears and rollbacks agree.
enum ShortcutAction: UInt32, CaseIterable, Identifiable {
    case noiseMode = 1, bluetoothOn = 2, bluetoothOff = 3, bluetoothToggle = 4
    case connectDevice = 5, disconnectDevice = 6, toggleDevice = 7
    var id: Self { self }
    var isPowerAction: Bool { self == .bluetoothOn || self == .bluetoothOff || self == .bluetoothToggle }
    static let deviceConnectionActions = allCases.filter { $0.connectionIntent != nil }
    var connectionIntent: DeviceConnectionIntent? {
        switch self {
        case .connectDevice: .connect
        case .disconnectDevice: .disconnect
        case .toggleDevice: .toggle
        default: nil
        }
    }

    var defaultsKey: String {
        switch self {
        case .noiseMode: "globalNoiseModeShortcut"
        case .bluetoothOn: "globalBluetoothOnShortcut"
        case .bluetoothOff: "globalBluetoothOffShortcut"
        case .bluetoothToggle: "globalBluetoothToggleShortcut"
        case .connectDevice: "globalConnectDeviceShortcut"
        case .disconnectDevice: "globalDisconnectDeviceShortcut"
        case .toggleDevice: "globalToggleDeviceShortcut"
        }
    }

    var title: String {
        switch self {
        case .noiseMode: tr("Switch noise mode")
        case .bluetoothOn: tr("Turn Bluetooth on")
        case .bluetoothOff: tr("Turn Bluetooth off")
        case .bluetoothToggle: tr("Toggle Bluetooth")
        case .connectDevice: tr("Connect to device")
        case .disconnectDevice: tr("Disconnect device")
        case .toggleDevice: tr("Toggle device connection")
        }
    }

    func desiredPower(current: Bool) -> Bool? {
        switch self {
        case .bluetoothOn: true
        case .bluetoothOff: false
        case .bluetoothToggle: !current
        case .noiseMode, .connectDevice, .disconnectDevice, .toggleDevice: nil
        }
    }
}

enum DeviceConnectionIntent {
    case connect, disconnect, toggle

    func desiredConnection(whileConnected connected: Bool) -> Bool {
        switch self {
        case .connect: true
        case .disconnect: false
        case .toggle: !connected
        }
    }
}

struct ShortcutKey: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let title: String

    func matches(_ other: Self) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    init(keyCode: UInt32, modifiers: UInt32, title: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.title = title
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option),
              let key = event.charactersIgnoringModifiers,
              key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        var mask: UInt32 = 0
        var symbols = ""
        for (flag, carbon, symbol) in [
            (NSEvent.ModifierFlags.control, controlKey, "⌃"),
            (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
        ] where flags.contains(flag) {
            mask |= UInt32(carbon)
            symbols += symbol
        }
        self.init(keyCode: UInt32(event.keyCode), modifiers: mask,
                  title: symbols + (key == " " ? "␣" : key.uppercased()))
    }

    // Carbon cannot detect every app-specific shortcut. Protect common editing
    // and window commands even when no other process has registered them globally.
    var isStandardCommand: Bool {
        let character = title.last.map { String($0).uppercased() } ?? ""
        if modifiers == UInt32(cmdKey) { return ["A","C","F","H","M","N","O","P","Q","S","T","V","W","X","Z","␣"].contains(character) }
        return modifiers == UInt32(cmdKey | shiftKey) && ["Q","W","Z"].contains(character)
    }

    var isValid: Bool {
        let required = UInt32(cmdKey | controlKey | optionKey)
        let allowed = required | UInt32(shiftKey)
        return keyCode <= 127 && !title.isEmpty && (modifiers & required) != 0 && (modifiers & ~allowed) == 0
    }
}
