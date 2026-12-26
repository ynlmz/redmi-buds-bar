import AppKit
import SwiftUI

/// Shared measurements and color roles. The accent marks what is selected and nothing else, so the
/// active listening mode is the first thing seen. Colors are system colors: they follow the user's
/// accent color, light and dark appearance, and Increase Contrast.
enum Theme {
    static let panelWidth: CGFloat = 354
    static let panelCornerRadius: CGFloat = 16
    static let margin: CGFloat = 14
    static let sectionSpacing: CGFloat = 16
    static let groupRadius: CGFloat = 10
    static let controlRadius: CGFloat = 7
    static let rowInset: CGFloat = 12

    static let accent = Color.accentColor
    /// Behind text and glyphs in `onSelection`. macOS keeps this pair legible for every accent color.
    static let selection = Color(nsColor: .selectedContentBackgroundColor)
    static let onSelection = Color(nsColor: .alternateSelectedControlTextColor)
    /// Behind white text. System red would leave it at 3.7:1.
    static let alert = Color(red: 0.8, green: 0.18, blue: 0.16)
    static let groupFill = Color(nsColor: .quaternarySystemFill)
    static let controlFill = Color(nsColor: .tertiarySystemFill)
    static let trackFill = Color(nsColor: .secondarySystemFill)
    /// The raised part of a neutral control, such as the selected segment.
    static let raisedFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.2) : .white
    })

    /// Used when a selection moves; no animation when Reduce Motion is on.
    static func select(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }
}

extension Image {
    static func earbud(_ side: EarbudSide) -> Image { Image(systemName: side.symbol) }
}

enum EarbudSide {
    case left, right

    /// The single-earbud symbols need macOS 26. Older systems would draw nothing at all.
    fileprivate var symbol: String { self == .left ? Self.leftSymbol : Self.rightSymbol }
    private static let leftSymbol = available("earbud.left")
    private static let rightSymbol = available("earbud.right")

    private static func available(_ name: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "earbuds"
    }
}
