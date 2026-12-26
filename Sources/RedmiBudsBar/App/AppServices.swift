import Foundation

/// The parts of the app that talk to macOS and to Bluetooth.
@MainActor
struct AppServices {
    let makeModel: () -> BudsViewModel
    let bluetoothMenu: BluetoothDeviceMenu
    let bluetoothStatus: NativeBluetoothStatus
    let didLaunch: (_ openPanel: @escaping () -> Void) -> Void

    static var current: Self {
        #if DEBUG
        if CommandLine.arguments.contains("--demo") { return demo() }
        #endif
        return Self(makeModel: { BudsViewModel() }, bluetoothMenu: BluetoothDeviceMenu(),
                    bluetoothStatus: NativeBluetoothStatus(),
                    didLaunch: { _ in LaunchAtLogin.applyDefaultOnFirstRun() })
    }
}

#if DEBUG
import BudsProtocol
import IOKit

extension AppServices {
    /// `swift run RedmiBudsBar --demo` shows the whole app with simulated devices. It needs no earbuds and no
    /// Bluetooth permission, changes nothing on the Mac, and keeps its preferences apart from the installed app.
    static func demo() -> Self {
        var hardware = SimulatedEarbuds.Hardware()
        hardware.name = "REDMI Buds 8"
        hardware.battery = [0x55, 0x3E, 0xDA]  // 85%, 62%, case 90% and charging
        hardware.config[.gestures] = SimulatedEarbuds.Hardware.gestureData(longPress: .voiceAssistant)
        hardware.config[.equalizerPreset] = [EqualizerPreset.custom.rawValue]
        hardware.config[.equalizerCurve] = SimulatedEarbuds.Hardware.curveData(CustomEqualizerPreset.rock.curve)
        let earbuds = SimulatedEarbuds(hardware, latency: .milliseconds(120))
        let radio = SimulatedRadio()
        let status = NativeBluetoothStatus(simulated: .init(powerOn: true, devices: [.init(name: hardware.name, isBuds: true)]))
        let menu = BluetoothDeviceMenu(hasPowerHelper: { true }, runPower: { radio.isOn = $0; return true },
                                       pairedEndpoints: { radio.endpoints })
        return Self(makeModel: { withExtendedLifetime(earbuds) { earbuds.makeModel() } }, bluetoothMenu: menu,
                    bluetoothStatus: status, didLaunch: { openPanel in
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(500))  // The status item needs its place first.
                            openPanel()
                        }
                    })
    }

    @MainActor private final class SimulatedRadio {
        var isOn = true
        private var connected: Set<String> = ["simulated"]
        private let devices: [(id: String, name: String, kind: BluetoothMenuDeviceKind)] = [
            ("simulated", "REDMI Buds 8", .earbuds), ("keyboard", "Magic Keyboard", .keyboard),
            ("speaker", "Living Room Speaker", .speaker), ("phone", "Redmi Note 14", .phone),
        ]

        var endpoints: [PairedAudioEndpoint] {
            devices.map { device in
                PairedAudioEndpoint(
                    row: BluetoothMenuDevice(id: device.id, name: device.name, connected: isOn && connected.contains(device.id),
                                             supported: [.earbuds, .speaker].contains(device.kind), kind: device.kind),
                    open: { [self] receiver in
                        connected.insert(device.id)
                        Task { try? await Task.sleep(for: .seconds(1)); receiver.onResult?(true) }
                        return kIOReturnSuccess
                    },
                    close: { [self] in connected.remove(device.id); return kIOReturnSuccess })
            }
        }
    }
}
#endif
