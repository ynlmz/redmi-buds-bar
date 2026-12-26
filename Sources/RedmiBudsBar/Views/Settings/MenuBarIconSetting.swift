import SwiftUI

enum MenuBarIconStyle: String, CaseIterable {
    case earbuds, bluetooth

    static let defaultsKey = "menuBarIconStyle"
    static var current: Self {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .earbuds
    }

    var title: String {
        switch self {
        case .earbuds: tr("Earbuds")
        case .bluetooth: tr("Bluetooth")
        }
    }
}

struct MenuBarIconSetting: View {
    @Binding var style: MenuBarIconStyle
    let appearance: BluetoothIconAppearance
    let openAppearance: () -> Void

    var body: some View {
        SettingsMenuRow(title: tr("Menu bar icon"), value: style.title,
                        identifier: "menu-bar-icon-style", options: MenuBarIconStyle.allCases,
                        label: \.title, selection: $style, shortTitle: tr("Icon"))
            .groupRow()
        if style == .bluetooth {
            RowDivider()
            NavigationRow(title: tr("Appearance"), symbol: "paintbrush.pointed", value: appearanceSummary,
                          identifier: "bluetooth-icon-appearance", open: openAppearance)
        }
    }

    private var appearanceSummary: String {
        if appearance.size == .system { return appearance.style.title }
        return tr("%@, %@", appearance.style.title, appearance.size.title)
    }
}
