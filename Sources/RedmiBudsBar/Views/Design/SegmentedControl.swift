import SwiftUI

/// The moving part behind equally wide segments. It is a single view, so a change slides instead of
/// fading between two copies, and nothing but the thumb is redrawn on the way.
struct SelectionThumb<Content: View>: View {
    let index: Int?
    let count: Int
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            let width = area.size.width / CGFloat(max(count, 1))
            content
                .frame(width: width)
                .offset(x: width * CGFloat(index ?? 0))
                .opacity(index == nil ? 0 : 1)
        }
        .animation(Theme.select(reduceMotion), value: index)
        .accessibilityHidden(true)
    }
}

/// Neutral segmented control. Secondary choices stay quieter than the accent-colored selection.
struct SegmentedControl<T: Hashable>: View {
    let options: [T]
    let selection: T
    let title: (T) -> String
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { onSelect(option) } label: {
                    Text(title(option))
                        .font(.callout.weight(isSelected ? .medium : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background {
            SelectionThumb(index: options.firstIndex(of: selection), count: options.count) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.raisedFill)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                    .padding(2)
            }
        }
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
