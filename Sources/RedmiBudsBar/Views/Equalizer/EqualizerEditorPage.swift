import BudsProtocol
import SwiftUI

struct EqualizerEditorPage: View {
    let model: BudsViewModel
    let workspace: EqualizerWorkspace
    let close: () -> Void
    @State private var naming = false
    @State private var name = ""
    @State private var nameError: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        if let draft = workspace.draft {
            VStack(alignment: .leading, spacing: 12) {
                status(draft.session)
                EqualizerBandsEditor(curve: draft.session.curve) { band, gain in
                    update { $0.changeGain(gain, at: band) }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 10)
                .background(Theme.groupFill, in: RoundedRectangle(cornerRadius: Theme.groupRadius, style: .continuous))
                if naming { nameField(draft) } else { actions(draft) }
            }
            .onChange(of: naming) { _, value in nameFocused = value }
        }
    }

    @ViewBuilder private func status(_ session: EqualizerEditingSession) -> some View {
        HStack(spacing: 6) {
            if !session.isLive {
                Note(text: tr("Editing a copy. The earbuds stay unchanged."), symbol: "square.on.square")
            } else if session.requestedTarget != nil && model.equalizerApplyingTitle != nil {
                ProgressView().controlSize(.mini).accessibilityHidden(true)
                Note(text: tr("Updating earbuds…")).accessibilityAddTraits(.updatesFrequently)
            } else if let target = session.requestedTarget, model.equalizerChangeFailed {
                Note(text: tr("Earbuds didn’t confirm the equalizer change."), tone: .warning)
                Spacer(minLength: 0)
                Button(tr("Retry")) { send(target) }.controlSize(.small)
            } else if session.requestedTarget?.isActive(in: model.state) == true {
                Note(text: tr("Active on earbuds"), symbol: "checkmark.circle")
            } else if case .firmware = session.original {
                Note(text: tr("Sliders start flat. Edits apply live."))
            } else {
                Note(text: tr("Edits apply live."))
            }
        }
        .frame(minHeight: 20, alignment: .leading)
    }

    private func actions(_ draft: EqualizerWorkspace.Draft) -> some View {
        HStack {
            Button(tr("Reset")) { update { $0.reset() } }
                .help(tr("Restore the original EQ"))
                .disabled(!draft.session.canReset)
            Spacer()
            Button(tr("Save as preset…")) {
                name = draft.suggestedName
                nameError = nil
                naming = true
            }
        }
    }

    private func nameField(_ draft: EqualizerWorkspace.Draft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(tr("Preset name"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit { save(draft) }
                Button(tr("Cancel")) { naming = false }
                Button(tr("Save")) { save(draft) }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let nameError { Note(text: nameError, tone: .warning) }
        }
    }

    private func save(_ draft: EqualizerWorkspace.Draft) {
        nameError = workspace.save(name, curve: draft.session.curve)
        if nameError == nil { close() }
    }

    private func update(_ change: (inout EqualizerEditingSession) -> EqualizerEditingSession.Target?) {
        guard var draft = workspace.draft else { return }
        let target = change(&draft.session)
        workspace.draft = draft
        if let target { send(target) }
    }

    /// The view model serializes writes and keeps only the newest queued target.
    private func send(_ target: EqualizerEditingSession.Target) {
        switch target {
        case .firmware(let preset): model.setEqualizerPreset(preset)
        case .custom(let curve): model.applyCustomCurve(curve)
        case .saved(let preset): model.applySavedPreset(preset)
        }
    }
}
