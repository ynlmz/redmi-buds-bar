import AppKit
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test(requiresPanelRendering) @MainActor func bluetoothHeaderRemainsTwelvePointsFromTopEvenWithExtraHostHeight() throws {
    for poweredControl in [false, true] {
        for scheme in [ColorScheme.light, .dark] {
            let content = BluetoothPanelChrome(onHeight: { _ in }) {
                HStack {
                    Rectangle().fill(.red).frame(width: 3, height: 24)
                    Text("Bluetooth").font(.title3.weight(.semibold))
                    Spacer()
                    BluetoothPanelPowerSwitch(state: .init(observed: true,
                        optedIn: poweredControl, helperAvailable: true, powerPending: false,
                        devicePending: false)) { _ in }
                }
                Text("CONNECTED DEVICES").font(.caption2)
                Text("Redmi Buds 6 Lite").padding(8)
                Text("PAIRED DEVICES").font(.caption2)
                Text("Bluetooth Speaker").padding(8)
                Divider()
                Text("Bluetooth Settings…").font(.callout)
            }.sizedContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.colorScheme, scheme)
            for height in [245.0, 330.0] {
                let renderer = ImageRenderer(content: content.frame(width: Theme.panelWidth, height: height))
                let image = try #require(renderer.cgImage)
                let bitmap = NSBitmapImageRep(cgImage: image)
                #expect(CGFloat(image.width) == Theme.panelWidth)
                #expect(abs(Double(image.height) - height) < 1.1)
                let matchingRows = (0..<image.height).filter { y in
                    (14...20).contains { x in
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                        return color.redComponent > color.greenComponent + 0.40 && color.alphaComponent > 0.8
                    }
                }
                let start = try #require(matchingRows.first)
                #expect((12...13).contains(start))
                #expect(matchingRows.count == 24)
            }
        }
    }
}
