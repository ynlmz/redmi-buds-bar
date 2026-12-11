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
    let openAppearance: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            styleRow
            if style == .bluetooth {
                Button(action: openAppearance) {
                    HStack(spacing: 7) {
                        Image(systemName: "paintbrush.pointed")
                            .foregroundStyle(Theme.accent).accessibilityHidden(true)
                        Text(tr("Appearance…"))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .font(.callout)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bluetooth-icon-appearance")
            }
        }
    }

    private var styleRow: some View {
        let title = tr("Menu bar icon")
        return HStack(spacing: 10) {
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
