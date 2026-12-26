import Observation

enum PanelPage: Equatable {
    case controls, equalizer, equalizerEditor, gestures, find
    case settings, shortcuts, appearance

    /// The page that Back returns to. Nil on the first page.
    var parent: Self? {
        switch self {
        case .controls: nil
        case .equalizer, .gestures, .find, .settings: .controls
        case .equalizerEditor: .equalizer
        case .shortcuts, .appearance: .settings
        }
    }

    /// Pages that show live earbud state have nothing to show without a control session.
    var needsConnection: Bool {
        switch self {
        case .equalizer, .equalizerEditor, .gestures, .find: true
        case .controls, .settings, .shortcuts, .appearance: false
        }
    }
}

/// The panel opens on the controls: battery and listening mode are why people open it. Only an equalizer
/// that is being edited stays open, because a click outside the panel must not discard an unsaved curve.
@MainActor
@Observable
final class PanelNavigation {
    var page = PanelPage.controls

    func back() { page = page.parent ?? .controls }
    /// The edited equalizer is gone, so there is no reason left to open the panel anywhere but the controls.
    func editorDidClose() { if page == .equalizerEditor { page = .controls } }
    func panelDidClose() { if page != .equalizerEditor { page = .controls } }
}
