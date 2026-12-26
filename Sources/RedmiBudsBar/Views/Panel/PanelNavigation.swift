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

/// The panel always opens on the controls: battery and listening mode are why people open it.
@MainActor
@Observable
final class PanelNavigation {
    var page = PanelPage.controls

    func back() { page = page.parent ?? .controls }
    func panelDidClose() { page = .controls }
}
