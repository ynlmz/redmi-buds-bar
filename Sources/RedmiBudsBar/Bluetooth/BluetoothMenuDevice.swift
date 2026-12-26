import Foundation

enum BluetoothMenuDeviceKind: CaseIterable {
    case earbuds, headphones, speaker, audio, phone, computer, keyboard, mouse, keyboardAndMouse, gameController, unknown

    static func identify(major: UInt32, minor: UInt32, isKnownBuds: Bool) -> Self {
        switch major {
        case 1: return .computer
        case 2: return .phone
        case 4:
            if isKnownBuds && [0, 1, 2, 6].contains(minor) { return .earbuds }
            switch minor {
            case 1, 2, 6: return .headphones
            case 5: return .speaker
            default: return .audio
            }
        case 5:
            switch minor & 0x30 {
            case 0x10: return .keyboard
            case 0x20: return .mouse
            case 0x30: return .keyboardAndMouse
            default: return [1, 2].contains(minor & 0x0F) ? .gameController : .unknown
            }
        case 0, 31: return isKnownBuds ? .earbuds : .unknown
        default: return .unknown
        }
    }

    var symbol: String {
        switch self {
        case .earbuds, .headphones: "headphones"
        case .speaker: "hifispeaker"
        case .audio: "waveform"
        case .phone: "iphone"
        case .computer: "laptopcomputer"
        case .keyboard: "keyboard"
        case .mouse: "computermouse"
        case .keyboardAndMouse: "keyboard"
        case .gameController: "gamecontroller"
        case .unknown: "antenna.radiowaves.left.and.right"
        }
    }

    var title: String {
        switch self {
        case .earbuds: tr("Bluetooth earbuds")
        case .headphones: tr("Bluetooth headphones")
        case .speaker: tr("Bluetooth speaker")
        case .audio: tr("Bluetooth audio device")
        case .phone: tr("Bluetooth phone")
        case .computer: tr("Bluetooth computer")
        case .keyboard: tr("Bluetooth keyboard")
        case .mouse: tr("Bluetooth mouse")
        case .keyboardAndMouse: tr("Bluetooth keyboard and mouse")
        case .gameController: tr("Bluetooth game controller")
        case .unknown: tr("Bluetooth device")
        }
    }
}

struct BluetoothMenuDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let connected: Bool
    let supported: Bool
    var kind: BluetoothMenuDeviceKind = .unknown

    static func menuOrder(_ entries: [Self]) -> [Self] {
        let grouped = groups(entries)
        return grouped.connected + grouped.paired
    }

    static func supportsActions(major: UInt32, minor: UInt32, isKnownBuds: Bool) -> Bool {
        // Accept supported A/V classes, or a recognized earbuds model reported as
        // unclassified. A friendly name never turns a phone, keyboard or mouse into headphones.
        if major == 4 { return [1, 2, 5, 6, 7].contains(minor) || (minor == 0 && isKnownBuds) }
        return (major == 0 || major == 31) && isKnownBuds
    }

    static func groups(_ entries: [Self]) -> (connected: [Self], paired: [Self]) {
        let ordered = entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var seen = Set<String>()
        let unique = (ordered.filter(\.connected) + ordered.filter { !$0.connected })
            .filter { seen.insert($0.id).inserted }
        return (unique.filter(\.connected), unique.filter { !$0.connected })
    }
}
