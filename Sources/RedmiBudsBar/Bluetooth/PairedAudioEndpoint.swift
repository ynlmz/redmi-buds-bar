import BudsProtocol
import IOBluetooth

@MainActor
final class ConnectionReceiver: NSObject {
    var onResult: ((Bool) -> Void)?
    @objc nonisolated func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        onMain { self.onResult?(status == kIOReturnSuccess) }
    }
}

/// Snapshot and operations are bound to the same framework device. IOBluetooth opens
/// a Classic link; macOS owns individual audio profiles and audio output routing.
@MainActor
struct PairedAudioEndpoint {
    let row: BluetoothMenuDevice
    let open: (ConnectionReceiver) -> IOReturn
    let close: () -> IOReturn

    static func systemInventory() -> [Self] {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return paired.compactMap { device in
            guard let id = device.addressString else { return nil }
            let name = device.name ?? tr("Unknown device")
            let major = UInt32(device.deviceClassMajor), minor = UInt32(device.deviceClassMinor)
            let isKnownBuds = BudsModel.isRedmiBuds(name: name)
            let row = BluetoothMenuDevice(id: id, name: name, connected: device.isConnected(),
                supported: BluetoothMenuDevice.supportsActions(major: major, minor: minor, isKnownBuds: isKnownBuds),
                kind: BluetoothMenuDeviceKind.identify(major: major, minor: minor, isKnownBuds: isKnownBuds))
            return Self(row: row,
                open: { device.openConnection($0, withPageTimeout: 0x2000, authenticationRequired: true) },
                close: { device.closeConnection() })
        }
    }
}
