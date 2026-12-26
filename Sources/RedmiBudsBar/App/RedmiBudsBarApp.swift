import SwiftUI

@main
struct RedmiBudsBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The UI lives in an AppKit status item and panel owned by `AppDelegate`; SwiftUI needs at least one scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}
