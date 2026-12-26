import BudsProtocol
import SwiftUI

/// What each earbud does on a tap. The two columns match how the earbuds are worn.
struct GesturesPage: View {
    let model: BudsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = model.commandError { Note(text: error, tone: .warning) }
            HStack(spacing: 8) {
                columnTitle(tr("Left"), glyph: .earbud(.left))
                columnTitle(tr("Right"), glyph: .earbud(.right))
            }
            ForEach(TapType.displayOrder.filter { model.budsModel.supports(tap: $0) }, id: \.self) { tap in
                if let assignment = model.state.gestures.first(where: { $0.tap == tap }) {
                    row(tap.title) {
                        picker(tap: tap, position: .left, code: assignment.left)
                        picker(tap: tap, position: .right, code: assignment.right)
                    }
                }
            }
            if showsCycle, let cycle = model.state.ambientSoundCycle {
                row(tr("Long press cycles through")) {
                    cyclePicker(position: .left, value: cycle.left)
                    cyclePicker(position: .right, value: cycle.right)
                }
            }
        }
    }

    private func columnTitle(_ title: String, glyph: Image) -> some View {
        Label { Text(title) } icon: { glyph }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder pickers: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8, content: pickers).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func picker(tap: TapType, position: EarbudPosition, code: UInt8) -> some View {
        var options = model.budsModel.gestureActions(for: tap).map { (code: $0, title: tap.actionTitle(code: $0) ?? "") }
        if !options.contains(where: { $0.code == code }) {
            options.append((code, tr("Unknown (0x%02lX)", Int(code))))
        }
        return MenuField(title: tr("%@, %@", tap.title, position.title),
                         value: options.first { $0.code == code }?.title ?? "",
                         selection: Binding(get: { code }, set: { model.setGesture(tap: tap, position: position, action: $0) })) {
            ForEach(options, id: \.code) { Text($0.title).tag($0.code) }
        }
    }

    private var showsCycle: Bool {
        guard !model.budsModel.ambientSoundCycles.isEmpty,
              let long = model.state.gestures.first(where: { $0.tap == .long }) else { return false }
        return [long.left, long.right].contains(LongGestureAction.ambientSoundControl.rawValue)
    }

    private func cyclePicker(position: EarbudPosition, value: AmbientSoundCycle?) -> some View {
        MenuField(title: tr("%@, %@", tr("Long press cycles through"), position.title), value: value?.title ?? "—",
                  selection: Binding(get: { value }, set: { cycle in
                      if let cycle { model.setAmbientSoundCycle(position: position, cycle: cycle) }
                  })) {
            ForEach(model.budsModel.ambientSoundCycles, id: \.self) { Text($0.title).tag(AmbientSoundCycle?.some($0)) }
        }
    }
}
