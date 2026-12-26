import SwiftUI

/// Hover, press, focus, and disabled feedback for borderless controls. One place, so every custom
/// button in the panel answers the pointer and the keyboard the same way.
struct QuietButtonStyle: ButtonStyle {
    var radius: CGFloat = Theme.controlRadius
    var fill: Color = .clear
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .background(fill, in: shape)
            .background {
                if enabled && (hovered || configuration.isPressed) {
                    shape.fill(.primary.opacity(configuration.isPressed ? 0.12 : 0.06))
                }
            }
            .contentShape(shape)
            .contentShape(.focusEffect, shape)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}

/// Square icon button for the header and for row accessories.
struct IconButton: View {
    let title: String
    let symbol: String
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityLabel(title)
        .help(title)
    }
}
