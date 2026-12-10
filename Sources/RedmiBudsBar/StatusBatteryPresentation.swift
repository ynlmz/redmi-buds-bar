import AppKit
import BudsProtocol

struct StatusBatteryPresentation {
    let style: MenuBarBatteryStyle
    let percent: Int?
    let percentage: String?
    let detail: String?

    init(battery: BatteryStatus, isConnected: Bool, style: MenuBarBatteryStyle, locale: Locale) {
        self.style = style
        guard isConnected, style != .off, let percent = battery.lowestEarbudPercent else {
            self.percent = nil
            percentage = nil
            detail = nil
            return
        }
        self.percent = percent
        func formatted(_ value: Int) -> String {
            (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        }
        percentage = formatted(percent)
        detail = [(tr("Left"), battery.left), (tr("Right"), battery.right), (tr("Case"), battery.case)]
            .compactMap { name, level -> String? in
                guard let percent = level?.percent, (0...100).contains(percent) else { return nil }
                return tr("%@: %@", name, formatted(percent))
            }
            .joined(separator: " · ")
    }

    var ringPercent: Int? { style == .ring ? percent : nil }

    var title: NSAttributedString {
        guard style == .percentage, let percentage else { return NSAttributedString(string: "") }
        return NSAttributedString(
            string: "\u{2009}" + percentage,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)]
        )
    }
}

/// Draws the battery ring and the unchanged glyph as a single menu-bar image.
enum StatusBatteryRing {
    static func integrating(with icon: NSImage, percent: Int, fixedArtworkCanvas: Bool) -> NSImage {
        // The Bluetooth PNGs already contain the padding for a 24 pt ring.
        // Give symbol fallbacks enough padding without scaling the symbol.
        let side = max(24, ceil(hypot(icon.size.width, icon.size.height) + 2))
        let size = fixedArtworkCanvas ? icon.size : NSSize(width: side, height: side)
        let template = icon.isTemplate
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = min(rect.width, rect.height) / 2 - 0.9
            let bounds = NSRect(x: center.x - radius, y: center.y - radius,
                                width: radius * 2, height: radius * 2)
            let color: NSColor = template ? .black : .labelColor
            let track = NSBezierPath(ovalIn: bounds)
            track.lineWidth = 0.9
            color.withAlphaComponent(0.23).setStroke()
            track.stroke()

            let amount = min(100, max(0, percent))
            if amount > 0 {
                let progress: NSBezierPath
                if amount == 100 {
                    progress = NSBezierPath(ovalIn: bounds)
                } else {
                    progress = NSBezierPath()
                    progress.appendArc(withCenter: center, radius: radius, startAngle: 90,
                                       endAngle: 90 - CGFloat(amount) * 3.6, clockwise: true)
                    progress.lineCapStyle = .round
                }
                progress.lineWidth = 1.1
                color.setStroke()
                progress.stroke()
            }

            icon.draw(in: NSRect(x: center.x - icon.size.width / 2, y: center.y - icon.size.height / 2,
                                 width: icon.size.width, height: icon.size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
        image.isTemplate = template
        // Redraw the neutral ring in the current appearance, keeping the Bluetooth colors intact.
        image.cacheMode = .never
        return image
    }
}
