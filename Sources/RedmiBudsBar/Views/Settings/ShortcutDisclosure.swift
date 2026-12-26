import SwiftUI

/// A real, full-width button, not a gesture layered on top of a disclosure chevron.
/// Child controls are siblings, so editing options never activates the header.
struct ShortcutDisclosure<Content: View>: View {
    @Binding var isExpanded: Bool
    let title: String
    let identifier: String
    var symbol: String?
    var summary: String?
    var spokenSummary: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                        if let summary {
                            Text(verbatim: summary).font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(accessibleValue)
            .accessibilityIdentifier(identifier)

            if isExpanded { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessibleValue: String {
        [tr(isExpanded ? "Expanded" : "Collapsed"), spokenSummary ?? summary]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
