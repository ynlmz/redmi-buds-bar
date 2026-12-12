import CoreGraphics
import Foundation
import SwiftUI

/// Fixed two-dimensional color field: horizontal hue, vertical lightness.
struct BluetoothIconColorPlane: View {
    let point: BluetoothIconPlanePoint
    let rgb: BluetoothIconRGB
    let update: (BluetoothIconPlanePoint, Bool) -> Void
    @FocusState private var hasFocus: Bool
    @State private var isDragging = false
    private static let thumbInset: CGFloat = 10
    private var inset: CGFloat { Self.thumbInset }
    private let radius: CGFloat = 7

    var body: some View {
        GeometryReader { geometry in
            let usable = CGSize(width: max(1, geometry.size.width - inset * 2),
                                height: max(1, geometry.size.height - inset * 2))
            let position = point.location(in: usable)
            let thumb = CGPoint(x: inset + position.x, y: inset + position.y)
            ZStack {
                planeBackdrop
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(hasFocus ? Theme.accent : Color.primary.opacity(0.22), lineWidth: hasFocus ? 2 : 0.75))

                Circle().fill(Color(nsColor: rgb.nsColor))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .background(Circle().fill(.black.opacity(0.65)).padding(-1))
                    .shadow(color: .black.opacity(0.36), radius: 2, y: 1)
                    .frame(width: 17, height: 17)
                    .position(thumb)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { event in
                    hasFocus = true
                    guard isDragging || !nearThumb(event.startLocation, thumb)
                            || hypot(event.translation.width, event.translation.height) >= 2 else { return }
                    isDragging = true
                    select(event.location, size: usable, finished: false)
                }
                .onEnded { event in
                    defer { isDragging = false }
                    guard isDragging || !nearThumb(event.startLocation, thumb) else { return }
                    select(event.location, size: usable, finished: true)
                })
        }
        .frame(height: 86)
        .focusable(true, interactions: .edit)
        .focused($hasFocus)
        .onMoveCommand(perform: move)
        .help(tr("Drag to change hue and lightness. Use arrow keys when focused."))
        .accessibilityRepresentation {
            VStack {
                Slider(value: Binding(get: { point.hue }, set: { update(.init(hue: $0, lightness: point.lightness), true) })) {
                    Text(tr("Hue"))
                }
                Slider(value: Binding(get: { point.lightness }, set: { update(.init(hue: point.hue, lightness: $0), true) })) {
                    Text(tr("Lightness"))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tr("Color plane"))
        }
        .accessibilityIdentifier("bluetooth-color-plane")
    }

    @ViewBuilder private var planeBackdrop: some View {
        if let raster = Self.raster {
            Image(decorative: raster, scale: 1)
                .resizable(capInsets: EdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset))
                .interpolation(.high)
        } else {
            LinearGradient(colors: [.white, .gray, .black], startPoint: .top, endPoint: .bottom)
        }
    }

    // Reuse one sRGB image and stretch its center between the thumb insets.
    // Sampling the exact selection function avoids perceptual gradient interpolation
    // shifting the ink away from the pixel selected. No image work on pointer move.
    private static let raster: CGImage? = {
        let width = 512, height = 144, pad = Int(thumbInset), channels = 4
        let pixelsWide = width + pad * 2, pixelsHigh = height + pad * 2
        let bytesPerRow = pixelsWide * channels
        var bytes = [UInt8](repeating: 255, count: bytesPerRow * pixelsHigh)
        for y in 0..<pixelsHigh {
            let lightness = 1 - (Double(y - pad) + 0.5) / Double(height)
            for x in 0..<pixelsWide {
                let hue = (Double(x - pad) + 0.5) / Double(width)
                let rgb = BluetoothIconPlanePoint(hue: hue, lightness: lightness).rgb
                let index = y * bytesPerRow + x * channels
                bytes[index] = rgb.red
                bytes[index + 1] = rgb.green
                bytes[index + 2] = rgb.blue
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bitsPerPixel: channels * 8,
                       bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()

    // Merely setting focus on the thumb preserves arbitrary HEX saturation.
    private func nearThumb(_ location: CGPoint, _ thumb: CGPoint) -> Bool {
        hypot(location.x - thumb.x, location.y - thumb.y) <= 8
    }

    private func select(_ location: CGPoint, size: CGSize, finished: Bool) {
        let adjusted = CGPoint(x: location.x - inset, y: location.y - inset)
        if let next = BluetoothIconPlanePoint(location: adjusted, size: size) { update(next, finished) }
    }

    private func move(_ direction: MoveCommandDirection) {
        let next: BluetoothIconPlanePoint
        switch direction {
        case .left: next = point.offset(hue: -0.015)
        case .right: next = point.offset(hue: 0.015)
        case .up: next = point.offset(lightness: 0.025)
        case .down: next = point.offset(lightness: -0.025)
        default: return
        }
        update(next, true)
    }
}
