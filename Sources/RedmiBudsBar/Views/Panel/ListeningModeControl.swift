import BudsProtocol
import SwiftUI

/// The panel's main control: one track, one thumb. The thumb moves as soon as a mode is chosen.
/// Earbuds usually confirm at once; only a slow change is shown as pending, so a normal one never flickers.
struct ListeningModeControl: View {
    let modes: [AmbientSoundMode]
    let active: AmbientSoundMode?
    let pending: AmbientSoundMode?
    let select: (AmbientSoundMode) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSlow = false

    private static let trackHeight: CGFloat = 44

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(modes, id: \.self) { mode in
                segment(mode, isShown: mode == (pending ?? active))
            }
        }
        .background(alignment: .top) {
            SelectionThumb(index: (pending ?? active).flatMap(modes.firstIndex), count: modes.count) {
                Capsule().fill(Theme.selection).opacity(isSlow ? 0.6 : 1).padding(3)
            }
            .frame(height: Self.trackHeight)
        }
        .background(alignment: .top) {
            Capsule().fill(Theme.controlFill).frame(height: Self.trackHeight)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isSlow)
        .disabled(isSlow)
        .task(id: pending) {
            isSlow = false
            guard pending != nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            isSlow = true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Noise control"))
    }

    private func segment(_ mode: AmbientSoundMode, isShown: Bool) -> some View {
        Button { if pending == nil { select(mode) } } label: {
            VStack(spacing: 5) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isShown ? Theme.onSelection : .primary)
                    .frame(maxWidth: .infinity, minHeight: Self.trackHeight, maxHeight: Self.trackHeight)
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
