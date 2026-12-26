import BudsProtocol
import SwiftUI

/// The curve is the control: drag a band, or focus it and use the arrow keys.
struct EqualizerBandsEditor: View {
    let curve: EqualizerCurve
    let changeGain: (_ band: Int, _ gain: Int) -> Void
    @FocusState private var focusedBand: Int?

    private static let plotHeight: CGFloat = 132
    private static let plotInset: CGFloat = 12

    var body: some View {
        VStack(spacing: 6) {
            labels { band in
                let gain = curve.gains[band]
                Text(verbatim: gain > 0 ? "+\(gain)" : "\(gain)")
                    .fontWeight(.medium)
                    .foregroundStyle(gain == 0 ? .secondary : .primary)
            }
            GeometryReader { geometry in
                let plot = EqualizerPlot(size: geometry.size, inset: Self.plotInset)
                ZStack(alignment: .topLeading) {
                    EqualizerCurveChart(curve: curve, inset: Self.plotInset).accessibilityHidden(true)
                    ForEach(curve.gains.indices, id: \.self) { band in handle(band, in: plot) }
                }
            }
            .frame(height: Self.plotHeight)
            labels { band in
                Text(verbatim: Self.shortLabel(EqualizerCurve.bandFrequencies[band])).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Band gains (dB)"))
    }

    private func labels<Content: View>(@ViewBuilder _ content: @escaping (Int) -> Content) -> some View {
        HStack(spacing: 0) {
            ForEach(curve.gains.indices, id: \.self) { band in content(band).frame(maxWidth: .infinity) }
        }
        .font(.subheadline.monospacedDigit())
        .accessibilityHidden(true)
    }

    private func handle(_ band: Int, in plot: EqualizerPlot) -> some View {
        let gain = curve.gains[band]
        let width = plot.size.width / CGFloat(curve.gains.count)
        let focused = focusedBand == band
        return ZStack {
            Capsule().fill(Theme.trackFill).frame(width: 3)
            Circle()
                .fill(.white)
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 2.5))
                .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                .frame(width: 14, height: 14)
                .background {
                    if focused { Circle().fill(Color(nsColor: .keyboardFocusIndicatorColor)).frame(width: 22, height: 22) }
                }
                .position(x: width / 2, y: plot.y(Double(gain)))
        }
        .frame(width: width, height: plot.size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            focusedBand = band
            set(band, plot.gain(atY: drag.location.y))
        })
        .focusable()
        .focused($focusedBand, equals: band)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            set(band, gain + (press.key == .upArrow ? 1 : -1))
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            let next = band + (press.key == .rightArrow ? 1 : -1)
            if curve.gains.indices.contains(next) { focusedBand = next }
            return .handled
        }
        .offset(x: width * CGFloat(band))
        .accessibilityElement()
        .accessibilityLabel(Self.spokenLabel(EqualizerCurve.bandFrequencies[band]))
        .accessibilityValue(tr("%@ dB", gain > 0 ? "+\(gain)" : "\(gain)"))
        .accessibilityAdjustableAction { direction in set(band, gain + (direction == .increment ? 1 : -1)) }
    }

    private func set(_ band: Int, _ gain: Int) {
        guard EqualizerCurve.gainRange.contains(gain), gain != curve.gains[band] else { return }
        changeGain(band, gain)
    }

    private static func shortLabel(_ frequency: Int) -> String {
        frequency < 1000 ? "\(frequency)" : "\(frequency / 1000)k"
    }

    private static func spokenLabel(_ frequency: Int) -> String {
        frequency < 1000 ? tr("%d Hz", frequency) : tr("%d kHz", frequency / 1000)
    }
}
