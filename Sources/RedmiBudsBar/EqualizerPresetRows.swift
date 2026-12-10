import SwiftUI

/// A single, full-width button owns disclosure, including taps on the title, count, and chevron.
struct GenrePresetSection<Content: View>: View {
    @Binding var expanded: Bool
    let count: Int
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 22, height: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("More presets")).font(.callout.weight(.semibold))
                        Text(tr("Genre starting points")).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(count.formatted())
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.controlFill, in: Capsule())
                        .accessibilityHidden(true)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.99))
            .accessibilityValue(expanded ? tr("Expanded") : tr("Collapsed"))

            if expanded { content }
        }
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Applying a preset and opening an editable copy are separate buttons.
struct CopyableEQPresetRow: View {
    let title: String
    let detail: String?
    let symbol: String
    let selected: Bool
    let canEdit: Bool
    let apply: () -> Void
    let editCopy: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: apply) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selected ? Theme.accent : Color.secondary)
                        .frame(width: 23, height: 24)
                        .background(selected ? Theme.selectedFill : Theme.controlFill,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.caption.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail {
                            Text(detail).font(.caption2).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark").font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.accent).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .frame(minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.98))
            .accessibilityAddTraits(selected ? .isSelected : [])

            Button(action: editCopy) {
                Image(systemName: "pencil").font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(PressScaleStyle())
            .help(tr("Edit a copy"))
            .accessibilityLabel(tr("Edit a copy of %@", title))
            .disabled(!canEdit)
        }
    }
}
