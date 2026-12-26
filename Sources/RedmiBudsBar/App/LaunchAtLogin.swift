import Foundation
import ServiceManagement

enum LaunchAtLogin {
    enum Status: Equatable {
        case off, on
        /// Registered, but macOS waits for the user's approval in System Settings.
        case needsApproval
    }

    private static let configuredKey = "didApplyLaunchAtLoginDefault"

    static var status: Status {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Log.app.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Enables launch at login the first time the app runs. Later changes by the user are respected.
    static func applyDefaultOnFirstRun() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: configuredKey) else { return }
        defaults.set(true, forKey: configuredKey)
        setEnabled(true)
    }
}
