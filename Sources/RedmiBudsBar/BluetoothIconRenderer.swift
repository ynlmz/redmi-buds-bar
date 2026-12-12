import AppKit

/// Sizes are anchored to the visible macOS menu-bar glyph, not AppKit's padded image size.
/// On the reference 2× display that glyph spans approximately 17 × 28 physical pixels.
struct BluetoothIconGeometry {
    let scale: CGFloat
    init(_ preset: BluetoothIconSize) { scale = preset.scale }

    private func scaled(_ value: CGFloat) -> CGFloat { value * scale }

    var canvas: NSSize { NSSize(width: scaled(19), height: scaled(19)) }
    var glyphOpticalBounds: NSSize { NSSize(width: scaled(8.5), height: scaled(14)) }

    // The stem is intentionally narrower than the diagonals, as in the reference
    // menu-bar glyph. Optical extent and stroke are explicit, independent metrics.
    var diagonalWidth: CGFloat { scaled(1.38) }
    var stemWidth: CGFloat { scaled(1.20) }

    var ringDiameter: CGFloat { scaled(17.3) }
    var ringTrackWidth: CGFloat { scaled(0.75) }
    var ringProgressWidth: CGFloat { scaled(0.95) }
}

@MainActor
enum BluetoothIconRenderer {
    static func makeImage(look: BluetoothIconLook, size: BluetoothIconSize, ringPercent: Int?,
                          previewAppearance: NSAppearance? = nil) -> NSImage {
        let geometry = BluetoothIconGeometry(size)
        let template = look.ink.isTemplate
        let image = NSImage(size: geometry.canvas, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let center = CGPoint(x: rect.midX, y: rect.midY)

            let draw = {
                // Keep the glyph in its own layer: a slash can clear its background,
                // and a custom tint affects only the glyph, never the neutral ring.
                context.saveGState()
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                drawGlyph(look.glyph, at: center, in: context, geometry: geometry)
                if !template {
                    context.setBlendMode(.sourceIn)
                    context.setFillColor(look.ink.nsColor.cgColor)
                    context.fill(rect)
                    context.setBlendMode(.normal)
                }
                context.endTransparencyLayer()
                context.restoreGState()

                if let ringPercent {
                    // At full charge, draw a single closed stroke without a halo from the track.
                    StatusBatteryRing.draw(percent: ringPercent, center: center, diameter: geometry.ringDiameter,
                                           trackWidth: geometry.ringTrackWidth, progressWidth: geometry.ringProgressWidth,
                                           trackOpacity: ringPercent < 100 ? 0.17 : nil, color: template ? .black : .labelColor)
                }
            }
            if let previewAppearance { previewAppearance.performAsCurrentDrawingAppearance(draw) }
            else { draw() }
            return true
        }
        image.isTemplate = template
        image.cacheMode = .never
        return image
    }

    nonisolated private static func drawGlyph(_ glyph: BluetoothIconGlyph, at center: CGPoint,
                                              in context: CGContext, geometry: BluetoothIconGeometry) {
        let s = geometry.scale
        let optical = geometry.glyphOpticalBounds
        let halfStroke = geometry.diagonalWidth / 2
        let halfWidth = optical.width / 2 - halfStroke
        let cap = optical.height / 2 - halfStroke
        let shoulder = cap * 0.5
        let dotX = optical.width / 2 + 1.05 * s
        let dotRadius = 1.05 * s
        // Center the actual stroke bounds, including the right-hand marker when present.
        let shift = glyph == .dot ? (dotX + dotRadius - optical.width / 2) / 2 : 0
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: center.x + x - shift, y: center.y + y)
        }

        // Symmetric top/bottom geometry removes the legacy template's optical offset.
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(geometry.stemWidth)
        context.addLines(between: [point(0, -cap), point(0, cap)])
        context.strokePath()
        context.setLineWidth(geometry.diagonalWidth)
        context.addLines(between: [point(-halfWidth, -shoulder), point(halfWidth, shoulder), point(0, cap)])
        context.addLines(between: [point(-halfWidth, shoulder), point(halfWidth, -shoulder), point(0, -cap)])
        context.strokePath()

        switch glyph {
        case .plain: break
        case .dot:
            let position = point(dotX, -2.7 * s)
            let radius = dotRadius
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(in: CGRect(x: position.x - radius, y: position.y - radius,
                                           width: radius * 2, height: radius * 2))
        case .slash:
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineCap(.round)
            let from = point(-4.9 * s, 5.2 * s)
            let to = point(4.9 * s, -5.2 * s)
            context.setBlendMode(.destinationOut)
            context.setLineWidth(3.0 * s)
            context.addLines(between: [from, to])
            context.strokePath()
            context.setBlendMode(.normal)
            context.setLineWidth(1.14 * s)
            context.addLines(between: [from, to])
            context.strokePath()
        }
    }
}
