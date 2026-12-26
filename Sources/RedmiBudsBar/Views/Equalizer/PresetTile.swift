import AppKit
import BudsProtocol
import SwiftUI

enum PresetTileMetrics {
    static let spacing: CGFloat = 6

    /// Whether every title fits a grid with this many columns. `reserved` is the width in a tile that is not text.
    @MainActor static func fit(_ titles: [String], columns: Int, reserved: CGFloat) -> Bool {
        let available = Theme.panelWidth - 2 * Theme.margin - CGFloat(columns - 1) * spacing
        let width = available / CGFloat(columns) - reserved
        let size = NSFont.preferredFont(forTextStyle: .callout).pointSize
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        return titles.allSatisfy { ($0 as NSString).size(withAttributes: [.font: font]).width <= width }
    }
}

/// One preset. Presets with a known curve show it, so they can be compared before trying them.
/// The accessory is a sibling button: editing a copy never applies the preset.
struct PresetTile<Accessory: View>: View {
    let title: String
    var curve: EqualizerCurve?
    let selected: Bool
    let apply: () -> Void
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 0) {
            Button(action: apply) {
                HStack(spacing: 8) {
                    if let curve {
                        EqualizerCurveShape(curve, inset: 1)
                            .stroke(selected ? Theme.onSelection : Theme.accent,
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 24, height: 16)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: title)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, alignment: curve == nil ? .center : .leading)
                }
                .padding(.leading, 10)
                .padding(.trailing, curve == nil ? 10 : 2)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(title)
            accessory
        }
        .foregroundStyle(selected ? Theme.onSelection : .primary)
        .background(selected ? Theme.selection : Theme.controlFill,
                    in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

extension PresetTile where Accessory == EmptyView {
    init(title: String, curve: EqualizerCurve? = nil, selected: Bool, apply: @escaping () -> Void) {
        self.init(title: title, curve: curve, selected: selected, apply: apply) { EmptyView() }
    }
}
