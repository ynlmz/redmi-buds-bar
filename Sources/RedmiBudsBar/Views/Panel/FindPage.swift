import BudsProtocol
import SwiftUI

struct FindPage: View {
    let model: BudsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Note(text: tr("Plays a loud sound. Remove the earbuds from your ears first."), tone: .warning)
            HStack(spacing: 8) {
                if model.budsModel.supportsFindPerEarbud {
                    button(.left, title: tr("Left"), glyph: .earbud(.left))
                    button(.right, title: tr("Right"), glyph: .earbud(.right))
                } else {
                    button(.both, title: tr("Find"), glyph: Image(systemName: "earbuds"))
                }
            }
            if let error = model.commandError { Note(text: error, tone: .warning) }
        }
    }

    private func button(_ target: FindTarget, title: String, glyph: Image) -> some View {
        let playing = model.findingTarget == target
        return Button { model.toggleFind(target) } label: {
            VStack(spacing: 6) {
                (playing ? Image(systemName: "stop.fill") : glyph)
                    .font(.system(size: 22, weight: .medium))
                    .frame(height: 28)
                    .accessibilityHidden(true)
                Text(playing ? tr("Stop") : title).font(.body.weight(.medium))
            }
            .foregroundStyle(playing ? .white : .primary)
            .frame(maxWidth: .infinity, minHeight: 76)
        }
        .buttonStyle(QuietButtonStyle(radius: Theme.groupRadius, fill: playing ? Theme.alert : Theme.controlFill))
        .accessibilityLabel(playing ? tr("Stop") : tr("Play a sound: %@", title))
    }
}
