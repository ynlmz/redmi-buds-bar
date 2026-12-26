import SwiftUI

/// Related rows on one surface, with an optional heading above it.
struct RowGroup<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { SectionTitle(title) }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.groupFill)
                .clipShape(RoundedRectangle(cornerRadius: Theme.groupRadius, style: .continuous))
        }
    }
}

struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct RowDivider: View {
    var body: some View { Divider().padding(.horizontal, Theme.rowInset) }
}

extension View {
    /// Insets that every row in a `RowGroup` shares, so labels and controls line up.
    func groupRow() -> some View {
        padding(.horizontal, Theme.rowInset).padding(.vertical, 5)
    }
}

/// Explains a control or reports a problem next to it.
struct Note: View {
    enum Tone { case plain, warning }

    let text: String
    var symbol: String?
    var tone = Tone.plain

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            if let symbol = symbol ?? (tone == .warning ? "exclamationmark.triangle.fill" : nil) {
                Image(systemName: symbol)
                    .foregroundStyle(tone == .warning ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
        }
        .labelStyle(NoteLabelStyle(showsIcon: symbol != nil || tone == .warning))
        .font(.subheadline)
        .foregroundStyle(tone == .warning ? .primary : .secondary)
    }
}

private struct NoteLabelStyle: LabelStyle {
    let showsIcon: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if showsIcon { configuration.icon }
            configuration.title
        }
    }
}

/// Opens another page. The whole row is one pointer, keyboard, and VoiceOver target.
struct NavigationRow: View {
    let title: String
    let symbol: String
    var value: String?
    var identifier: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let value {
                    Text(verbatim: value).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                Image(systemName: "chevron.forward")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .groupRow()
        }
        .buttonStyle(QuietButtonStyle(radius: 0))
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// Keep setting labels on the group's left edge and native switches on the right.
struct SettingSwitchRow<Accessory: View>: View {
    let title: String
    let accessibilityTitle: String
    @Binding var isOn: Bool
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityHidden(true)
                accessory()
            }
            Spacer(minLength: 8)
            Toggle(accessibilityTitle, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(accessibilityTitle)
        }
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }
}

struct SettingToggle: View {
    let title: String
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        SettingSwitchRow(title: title, accessibilityTitle: title, isOn: Binding(get: { isOn }, set: onChange)) {
            EmptyView()
        }
    }
}

/// Keep each native picker intact. Long translations stack instead of shrinking the control.
struct SettingsMenuRow<Value: Hashable>: View {
    let title: String
    let value: String
    let identifier: String
    let options: [Value]
    let label: (Value) -> String
    @Binding var selection: Value
    var shortTitle: String? = nil

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                caption.fixedSize()
                Spacer(minLength: 4)
                menu.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                caption
                menu
            }
        }
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }

    private var caption: some View {
        Text(shortTitle ?? title).accessibilityHidden(true)
    }

    private var menu: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { item in
                    Text(verbatim: label(item)).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: value).lineLimit(1)
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value))
        .accessibilityIdentifier(identifier)
    }
}

/// A pop-up menu that fills its column. The native pop-up button only grows as wide as its text.
struct MenuField<Value: Hashable, Options: View>: View {
    let title: String
    let value: String
    @Binding var selection: Value
    @ViewBuilder let options: Options

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { options }
                .labelsHidden()
                .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                // Two lines: in some languages the options differ only in their last word.
                Text(verbatim: value).lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(QuietButtonStyle())
        .menuIndicator(.hidden)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        .help(value)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
