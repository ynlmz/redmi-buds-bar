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
    /// The single-earbud symbols need macOS 26. Older systems would draw nothing at all.
    static func earbud(_ position: EarbudSide) -> Image {
        let name = position == .left ? "earbud.left" : "earbud.right"
        let exists = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        return Image(systemName: exists ? name : "earbuds")
    }
}

enum EarbudSide { case left, right }
