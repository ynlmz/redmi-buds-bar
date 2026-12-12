import SwiftUI

enum MenuBarBatteryStyle: String, CaseIterable {
    // Keep the stored value from the previous visual battery style.
    case ring = "gauge"
    case percentage, off

    static let defaultsKey = "menuBarBatteryStyle"
    private static let legacyKey = "showBatteryInMenuBar"

    static var current: Self { read(from: .standard) }

    static func read(from defaults: UserDefaults) -> Self {
        if let stored = defaults.string(forKey: defaultsKey), let style = Self(rawValue: stored) {
            return style
        }
        // Upgrade the old On state to Thin ring but never reveal a battery reading the user hid.
        return defaults.object(forKey: legacyKey) as? Bool == false ? .off : .ring
    }

    var title: String {
        switch self {
        case .ring: tr("Thin ring")
        case .percentage: tr("Percentage")
        case .off: tr("Off")
        }
    }
}

struct MenuBarBatterySetting: View {
    @AppStorage(MenuBarBatteryStyle.defaultsKey) private var style = MenuBarBatteryStyle.current

    var body: some View {
        SettingsMenuRow(title: tr("Menu bar battery"), value: style.title,
                        identifier: "menu-bar-battery-style", options: MenuBarBatteryStyle.allCases,
                        label: \.title, selection: $style, shortTitle: tr("Battery"))
            .help(tr("Shows the lower earbud charge."))
    }
}
