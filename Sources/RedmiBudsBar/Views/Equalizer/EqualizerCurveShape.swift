import BudsProtocol
import SwiftUI

/// Where a band and a gain sit inside a plot. Shared by the curve, the preset glyphs, and the editor handles.
struct EqualizerPlot {
    var size: CGSize
    var inset: CGFloat = 0

    private static let bands = CGFloat(EqualizerCurve.bandFrequencies.count)
    private static let range = EqualizerCurve.gainRange

    func x(_ band: Int) -> CGFloat { size.width * (CGFloat(band) + 0.5) / Self.bands }

    func y(_ gain: Double) -> CGFloat {
        let span = Double(Self.range.upperBound - Self.range.lowerBound)
        return inset + (size.height - 2 * inset) * (1 - (gain - Double(Self.range.lowerBound)) / span)
    }

    func gain(atY y: CGFloat) -> Int {
        let span = CGFloat(Self.range.upperBound - Self.range.lowerBound)
        let height = max(size.height - 2 * inset, 1)
        let gain = CGFloat(Self.range.upperBound) - (y - inset) / height * span
        return min(max(Int(gain.rounded()), Self.range.lowerBound), Self.range.upperBound)
    }
}

/// A smooth line through the band gains: the values written to the earbuds, not a measured response.
struct EqualizerCurveShape: Shape {
    var gains: GainVector
    var inset: CGFloat = 0
    /// Closes the outline along the 0 dB line, to fill what is boosted or cut.
    var closed = false

    init(_ curve: EqualizerCurve, inset: CGFloat = 0, closed: Bool = false) {
        gains = GainVector(values: curve.gains.map(Double.init))
        self.inset = inset
        self.closed = closed
    }

    var animatableData: GainVector {
        get { gains }
        set { gains = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let plot = EqualizerPlot(size: rect.size, inset: inset)
        let points = gains.values.enumerated().map { CGPoint(x: plot.x($0.offset), y: plot.y($0.element)) }
        guard let first = points.first, let last = points.last else { return Path() }
        var path = Path()
        path.move(to: CGPoint(x: 0, y: first.y))
        path.addLine(to: first)
        // Horizontal control points keep the line from overshooting the gains it connects.
        for (from, to) in zip(points, points.dropFirst()) {
            let middle = (from.x + to.x) / 2
            path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: last.y))
        if closed {
            path.addLine(to: CGPoint(x: rect.width, y: plot.y(0)))
            path.addLine(to: CGPoint(x: 0, y: plot.y(0)))
            path.closeSubpath()
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Lets SwiftUI interpolate between two presets, so a change of preset reads as a change of shape.
struct GainVector: VectorArithmetic {
    var values: [Double]

    static let zero = Self(values: [])
    static func + (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, +) }
    static func - (lhs: Self, rhs: Self) -> Self { combine(lhs, rhs, -) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    private static func combine(_ lhs: Self, _ rhs: Self, _ operation: (Double, Double) -> Double) -> Self {
        let count = max(lhs.values.count, rhs.values.count)
        return Self(values: (0..<count).map { index in
            operation(index < lhs.values.count ? lhs.values[index] : 0, index < rhs.values.count ? rhs.values[index] : 0)
        })
    }
}

/// Read-only curve with a 0 dB line.
struct EqualizerCurveChart: View {
    let curve: EqualizerCurve
    var inset: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ZeroLine().stroke(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            EqualizerCurveShape(curve, inset: inset, closed: true).fill(Theme.accent.opacity(0.16))
            EqualizerCurveShape(curve, inset: inset).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .animation(Theme.select(reduceMotion), value: curve)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Band gains (dB)"))
        .accessibilityValue(zip(EqualizerCurve.bandFrequencies, curve.gains)
            .map { "\($0.0) Hz: \($0.1) dB" }.joined(separator: ", "))
    }
}

private struct ZeroLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}
