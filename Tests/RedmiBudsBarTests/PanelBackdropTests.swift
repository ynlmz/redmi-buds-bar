import AppKit
import Testing
@testable import RedmiBudsBar

@Suite @MainActor struct PanelBackdropTests {
    /// Rounding only the layer left square corners of blur and shadow around the panel.
    @Test func materialAndShadowFollowTheRoundedCorners() throws {
        let content = NSView()
        let backdrop = PanelBackdrop(content: content, cornerRadius: Theme.panelCornerRadius)
        backdrop.frame = NSRect(x: 0, y: 0, width: Theme.panelWidth, height: 300)
        #expect(content.frame == backdrop.bounds && content.layer?.masksToBounds == true)

        let mask = try #require(backdrop.maskImage)
        #expect(mask.capInsets.left * 2 < mask.size.width && mask.resizingMode == .stretch)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 120, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        mask.draw(in: NSRect(x: 0, y: 0, width: 200, height: 120))
        NSGraphicsContext.restoreGraphicsState()
        func alpha(_ x: Int, _ y: Int) -> CGFloat { bitmap.colorAt(x: x, y: y)?.alphaComponent ?? -1 }
        for (x, y) in [(1, 1), (198, 1), (1, 118), (198, 118)] { #expect(alpha(x, y) == 0) }
        for (x, y) in [(100, 60), (100, 1), (1, 60), (198, 60), (100, 118)] { #expect(alpha(x, y) == 1) }
    }
}
