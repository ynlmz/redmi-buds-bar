import AppKit

/// Sizes are anchored to the visible macOS menu-bar glyph, not AppKit's padded image size.
/// On the reference 2× display that glyph spans approximately 17 × 28 physical pixels.
struct BluetoothIconGeometry {
    let scale: CGFloat
    init(_ preset: BluetoothIconSize) { scale = preset.scale }

    private func scaled(_ value: CGFloat) -> CGFloat { value * scale }

    var canvas: NSSize { NSSize(width: scaled(19), height: scaled(19)) }
    var glyphOpticalBounds: NSSize { NSSize(width: scaled(8.5), height: scaled(14)) }

    // The public AppKit template has internal margins. Calibrate the drawn optical
    // bounds at 2× rather than equating the complete template to the menu-bar glyph.
    func templateSize(for original: NSSize) -> NSSize {
        NSSize(width: original.width * glyphOpticalBounds.width / 10,
               height: original.height * glyphOpticalBounds.height / 16.65)
    }

    var ringDiameter: CGFloat { scaled(16.8) }
    var ringTrackWidth: CGFloat { scaled(0.75) }
    var ringProgressWidth: CGFloat { scaled(0.95) }
}

@MainActor
enum BluetoothIconRenderer {
    private static let nativeTemplate = NSImage(named: NSImage.bluetoothTemplateName)

    static func makeImage(look: BluetoothIconLook, size: BluetoothIconSize, ringPercent: Int?,
                          previewAppearance: NSAppearance? = nil) -> NSImage {
        let geometry = BluetoothIconGeometry(size)
        let template = look.ink.isTemplate
        let source = nativeTemplate
        let image = NSImage(size: geometry.canvas, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let center = CGPoint(x: rect.midX, y: rect.midY)

            let draw = {
                // Keep the glyph in its own layer: a slash can clear its background,
                // and a custom tint affects only the glyph, never the neutral ring.
                context.saveGState()
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                drawGlyph(look.glyph, source: source, at: center, in: context, geometry: geometry)
                if !template {
                    context.setBlendMode(.sourceIn)
                    context.setFillColor(look.ink.nsColor.cgColor)
                    context.fill(rect)
                    context.setBlendMode(.normal)
                }
                context.endTransparencyLayer()
                context.restoreGState()

                if let ringPercent {
                    StatusBatteryRing.draw(percent: ringPercent, center: center, diameter: geometry.ringDiameter,
                                           trackWidth: geometry.ringTrackWidth, progressWidth: geometry.ringProgressWidth,
                                           color: template ? .black : .labelColor)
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

    nonisolated private static func drawGlyph(_ glyph: BluetoothIconGlyph, source: NSImage?,
                                              at center: CGPoint, in context: CGContext, geometry: BluetoothIconGeometry) {
        let s = geometry.scale
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: center.x + x * s, y: center.y + y * s) }
        if let source {
            let size = geometry.templateSize(for: source.size)
            source.draw(in: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                   width: size.width, height: size.height), from: .zero,
                        operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            // Vector fallback for platforms that do not ship the public AppKit image.
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(1.25 * s)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addLines(between: [point(-3.6, -3.9), point(3.6, 3.1), point(0, 6.35),
                                       point(0, -6.35), point(3.6, -3.1), point(-3.6, 3.9)])
            context.strokePath()
        }

        switch glyph {
        case .plain: break
        case .dot:
            let position = point(5.25, -2.7)
            let radius = 1.05 * s
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(in: CGRect(x: position.x - radius, y: position.y - radius,
                                           width: radius * 2, height: radius * 2))
        case .slash:
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineCap(.round)
            let from = point(-4.9, 5.2)
            let to = point(4.9, -5.2)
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
