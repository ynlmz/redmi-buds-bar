import BudsProtocol
import SwiftUI

/// The panel's main control: one track, one thumb. The thumb moves as soon as a mode is chosen and
/// turns solid once the earbuds confirm it, so a slow or failed change is visible as such.
struct ListeningModeControl: View {
    let modes: [AmbientSoundMode]
    let active: AmbientSoundMode?
    let pending: AmbientSoundMode?
    let select: (AmbientSoundMode) -> Void
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let trackHeight: CGFloat = 44

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(modes, id: \.self) { mode in
                segment(mode, isShown: mode == (pending ?? active))
            }
        }
        .background(alignment: .top) {
            Capsule().fill(Theme.controlFill).frame(height: Self.trackHeight)
        }
        .animation(Theme.select(reduceMotion), value: pending ?? active)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: pending == nil)
        .disabled(pending != nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Noise control"))
    }

    private func segment(_ mode: AmbientSoundMode, isShown: Bool) -> some View {
        Button { select(mode) } label: {
            VStack(spacing: 5) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isShown ? Theme.onSelection : .primary)
                    .symbolEffect(.pulse.wholeSymbol, isActive: isShown && pending != nil && !reduceMotion)
                    .frame(maxWidth: .infinity, minHeight: Self.trackHeight, maxHeight: Self.trackHeight)
                    .background {
                        if isShown {
                            Capsule().fill(Theme.selection)
                                .opacity(pending == nil ? 1 : 0.6)
                                .padding(3)
                                .matchedGeometryEffect(id: "mode", in: namespace)
                        }
                    }
                    .accessibilityHidden(true)
                Text(mode.title)
                    .font(.callout.weight(isShown ? .semibold : .regular))
                    .foregroundStyle(isShown ? .primary : .secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Theme.groupRadius))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(mode.keyEquivalent, modifiers: .command)
        .help(tr("%@ (⌘%@)", mode.title, String(mode.keyEquivalent.character)))
        .accessibilityLabel(mode.title)
        .accessibilityValue(isShown && pending != nil ? tr("Changing…") : "")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

private extension AmbientSoundMode {
    var keyEquivalent: KeyEquivalent {
        switch self {
        case .noiseCancelling: "1"
        case .transparency: "2"
        case .off: "3"
        }
    }
}
