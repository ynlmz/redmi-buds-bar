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
        let title = tr("Menu bar battery")
        HStack(spacing: 10) {
            Text(title).font(.callout).accessibilityHidden(true)
            Spacer(minLength: 4)
            Menu {
                Picker(title, selection: $style) {
                    ForEach(MenuBarBatteryStyle.allCases, id: \.self) { item in
                        Text(verbatim: item.title).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.inline)
            } label: {
                Text(verbatim: style.title)
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(verbatim: style.title))
            .accessibilityIdentifier("menu-bar-battery-style")
            .help(tr("Shows the lower earbud charge."))
        }
    }
}
