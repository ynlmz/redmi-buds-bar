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

enum StatusBatteryRing {
    /// The earbuds icon keeps its existing geometry. Bluetooth supplies its own scaled geometry.
    static func integrating(with icon: NSImage, percent: Int) -> NSImage {
        let side = max(24, ceil(hypot(icon.size.width, icon.size.height) + 2))
        let template = icon.isTemplate
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            draw(percent: percent, center: center, diameter: side - 1.8, trackWidth: 0.9, progressWidth: 1.1,
                 trackOpacity: 0.23, color: template ? .black : .labelColor)
            icon.draw(in: NSRect(x: center.x - icon.size.width / 2, y: center.y - icon.size.height / 2,
                                 width: icon.size.width, height: icon.size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
        image.isTemplate = template
        image.cacheMode = .never
        return image
    }

    static func draw(percent: Int, center: NSPoint, diameter: CGFloat, trackWidth: CGFloat,
                     progressWidth: CGFloat, trackOpacity: CGFloat?, color: NSColor) {
        let radius = diameter / 2
        let bounds = NSRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)
        if let trackOpacity {
            let track = NSBezierPath(ovalIn: bounds)
            track.lineWidth = trackWidth
            color.withAlphaComponent(trackOpacity).setStroke()
            track.stroke()
        }

        let amount = min(100, max(0, percent))
        guard amount > 0 else { return }
        let progress: NSBezierPath
        if amount == 100 {
            progress = NSBezierPath(ovalIn: bounds)
        } else {
            progress = NSBezierPath()
            progress.appendArc(withCenter: center, radius: radius, startAngle: 90,
                               endAngle: 90 - CGFloat(amount) * 3.6, clockwise: true)
            progress.lineCapStyle = .round
        }
        progress.lineWidth = progressWidth
        color.setStroke()
        progress.stroke()
    }
}
