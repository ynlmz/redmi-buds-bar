import BudsProtocol
import SwiftUI

/// Three charge rings, the same form as the ring around the menu bar icon.
struct BatteryStrip: View {
    let battery: BatteryStatus

    var body: some View {
        HStack(spacing: 8) {
            BatteryReadout(title: tr("Left"), glyph: .earbud(.left), level: battery.left)
            BatteryReadout(title: tr("Right"), glyph: .earbud(.right), level: battery.right)
            BatteryReadout(title: tr("Case"), glyph: Image(systemName: "earbuds.case"), level: battery.case)
        }
    }
}

/// Unknown measurements are never shown as zero.
private struct BatteryReadout: View {
    let title: String
    let glyph: Image
    let level: BatteryLevel?
    private static let ringWidth: CGFloat = 3.5

    private var tint: Color {
        guard let level else { return .clear }
        if level.isCharging { return .green }
        return level.isLow ? .red : .primary.opacity(0.75)
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().strokeBorder(Theme.trackFill, lineWidth: Self.ringWidth)
                Circle().inset(by: Self.ringWidth / 2).trim(from: 0, to: Double(level?.percent ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                glyph.font(.system(size: 14, weight: .medium))
                    .foregroundStyle(level == nil ? .tertiary : .primary)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2) {
                    Text(verbatim: level.map { "\($0.percent)%" } ?? "—")
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(level == nil ? .secondary : .primary)
                    if level?.isCharging == true {
                        Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green)
                    }
                }
                Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(level.map { "\($0.percent)%" + ($0.isCharging ? ", " + tr("charging") : "") } ?? tr("Not reported"))
        .help(level == nil ? tr("Not reported") : "")
    }
}
