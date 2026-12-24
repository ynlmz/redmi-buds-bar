import AppKit
import BudsProtocol
import IOBluetooth

/// The control path deliberately has no power, pairing or ACL disconnect API.
@MainActor
struct EarbudControlEnvironment {
    struct Endpoint {
        let candidate: DeviceCandidate
        let isConnected: () -> Bool
        let observeDisconnect: (@escaping (String) -> Void) -> (() -> Void)?
        let open: (BudsModel.Identifier) -> Void
    }

    let schedule: ConnectionCoordinator.Schedule
    let workspace: NotificationCenter
    let isOnConsole: () -> Bool
    let observeConnect: (@escaping () -> Void) -> (() -> Void)?
    let paired: () -> [Endpoint]
    let releaseChannel: () -> Void

    static func system(_ transport: RFCOMMTransport) -> Self {
        Self(schedule: ConnectionCoordinator.systemSchedule, workspace: NSWorkspace.shared.notificationCenter, isOnConsole: {
            // A login item may start before didFinishLaunching in a switched-out
            // GUI session. Never assume that a missing session owns the console.
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            return session?[kCGSessionOnConsoleKey as String] as? Bool == true
        }, observeConnect: { callback in
            let receiver = NotificationBridge { onMain { callback() } }
            guard let token = IOBluetoothDevice.register(forConnectNotifications: receiver,
                selector: #selector(NotificationBridge.deviceConnected(_:device:))) else { return nil }
            return { withExtendedLifetime(receiver) { token.unregister() } }
        }, paired: {
            RFCOMMTransport.pairedBuds().map { device, candidate in
                Endpoint(candidate: candidate, isConnected: { device.isConnected() }, observeDisconnect: { callback in
                    let receiver = DisconnectReceiver { reported in onMain { callback(reported) } }
                    guard let token = device.register(forDisconnectNotification: receiver,
                        selector: #selector(DisconnectReceiver.disconnected(_:device:))) else { return nil }
                    return { withExtendedLifetime(receiver) { token.unregister() } }
                }, open: { model in transport.connect(to: device, model: model) })
            }
        }, releaseChannel: transport.disconnect)
    }
}

/// Objective-C target for IOBluetooth user notifications (selector based API).
private final class NotificationBridge: NSObject {
    private let onConnect: () -> Void

    init(onConnect: @escaping () -> Void) {
        self.onConnect = onConnect
    }

    @objc func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if BudsModel.isRedmiBuds(name: device.name) { onConnect() }
    }
}

private final class DisconnectReceiver: NSObject {
    let callback: (String) -> Void
    init(_ callback: @escaping (String) -> Void) { self.callback = callback }
    @objc func disconnected(_ token: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let id = device.addressString ?? device.name { callback(id) }
    }
}
