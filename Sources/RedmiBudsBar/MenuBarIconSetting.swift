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
    @AppStorage(MenuBarIconStyle.defaultsKey) private var style = MenuBarIconStyle.earbuds

    var body: some View {
        let title = tr("Menu bar icon")
        HStack(spacing: 10) {
            Text(title).font(.callout).accessibilityHidden(true)
            Spacer(minLength: 4)
            Menu {
                Picker(title, selection: $style) {
                    ForEach(MenuBarIconStyle.allCases, id: \.self) { item in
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
            .accessibilityIdentifier("menu-bar-icon-style")
        }
    }
}
