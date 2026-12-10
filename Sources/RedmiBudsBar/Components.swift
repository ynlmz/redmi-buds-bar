import BudsProtocol
import SwiftUI

/// Compact, nonanimated battery readout; unknown measurements are never shown as zero.
struct BatteryGauge: View {
    let title: String
    let symbol: String
    let level: BatteryLevel?

    private var color: Color {
        guard let level else { return .secondary }
        if level.isCharging { return .green }
        return level.percent <= 15 ? .red : Theme.accent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                Text(verbatim: level.map { "\($0.percent)%" } ?? "—")
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                if level?.isCharging == true {
                    Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green)
                }
            }
            if let level {
                ProgressView(value: Double(level.percent), total: 100)
                    .progressViewStyle(.linear).controlSize(.small).tint(color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(level.map { "\($0.percent)%" + ($0.isCharging ? ", " + tr("charging") : "") } ?? tr("Not reported"))
    }
}

struct ModeTile: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(isSelected ? Theme.accent : Color.secondary)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 65)
            .background(isSelected ? Theme.selectedFill : Theme.controlFill,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.55) : .clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct Chip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .background(isSelected ? Theme.selectedFill : Theme.controlFill, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Flat segmented control with a sliding selection indicator.
struct SegmentedControl<T: Hashable>: View {
    let options: [T]
    let selection: T
    let title: (T) -> String
    let onSelect: (T) -> Void
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(Theme.select(reduceMotion)) { onSelect(option) }
                } label: {
                    Text(title(option))
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Theme.selectedFill)
                                    .matchedGeometryEffect(id: "segmentSelection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.controlFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Keep setting labels on the card's left edge and native switches on the right.
struct SettingSwitchRow<Accessory: View>: View {
    let title: String
    let accessibilityTitle: String
    @Binding var isOn: Bool
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Text(title)
                    .font(.callout)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityHidden(true)
                accessory()
            }
            Spacer(minLength: 8)
            Toggle(accessibilityTitle, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .controlSize(.small)
                .accessibilityLabel(accessibilityTitle)
        }
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }
}

struct SettingToggle: View {
    let title: String
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        SettingSwitchRow(title: title, accessibilityTitle: title, isOn: Binding(get: { isOn }, set: onChange)) {
            EmptyView()
        }
    }
}
