import AppKit
import SwiftUI

/// The translucent, rounded background of the panel window.
///
/// The window server draws the blur and the window shadow, and it knows nothing about a layer's corner
/// radius: rounding only the layer leaves square corners around the panel. `maskImage` shapes all three.
final class PanelBackdrop: NSVisualEffectView {
    init(content: NSView, cornerRadius: CGFloat) {
        super.init(frame: .zero)
        material = .popover
        blendingMode = .behindWindow
        state = .active
        maskImage = Self.mask(cornerRadius: cornerRadius)
        // The mask does not apply to subviews, and a panel taller than the screen scrolls to its edges.
        content.wantsLayer = true
        content.layer?.cornerRadius = cornerRadius
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Created in code only") }

    /// The smallest image that stretches to any panel size without distorting its corners.
    static func mask(cornerRadius: CGFloat) -> NSImage {
        let corner = (cornerRadius * 1.6).rounded(.up)  // A continuous corner starts to curve before its radius.
        let side = corner * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: bounds).cgPath)
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: corner, left: corner, bottom: corner, right: corner)
        image.resizingMode = .stretch
        return image
    }
}
