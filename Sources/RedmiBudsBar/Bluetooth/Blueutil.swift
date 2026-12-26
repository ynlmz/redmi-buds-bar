import Foundation

/// The optional, user-installed Homebrew helper that can switch the Bluetooth radio.
enum Blueutil {
    static let preferenceKey = "experimentalBluetoothPowerControl"

    static func executable() -> URL? {
        let fm = FileManager.default
        for directory in ["/opt/homebrew", "/usr/local"] {
            let nominal = URL(fileURLWithPath: directory + "/bin/blueutil")
            let resolved = nominal.resolvingSymlinksInPath()
            let path = resolved.path
            guard path == nominal.path || (path.hasPrefix(directory + "/Cellar/blueutil/") && path.hasSuffix("/bin/blueutil")),
                  fm.isExecutableFile(atPath: path),
                  let attributes = try? fm.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let mode = attributes[.posixPermissions] as? NSNumber,
                  mode.intValue & 0o6022 == 0 else { continue }
            return resolved
        }
        return nil
    }

    /// Runs only an already installed executable from a validated standard location.
    /// Discards output; the power observer, not the process exit, confirms the result.
    static func setPower(_ on: Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let executable = executable() else { continuation.resume(returning: false); return }
                let process = Process()
                let finished = DispatchSemaphore(value: 0)
                process.executableURL = executable
                process.arguments = ["--power", on ? "1" : "0"]
                process.environment = ["PATH": "/usr/bin:/bin", "LANG": "C"]
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.terminationHandler = { _ in finished.signal() }
                do { try process.run() }
                catch { continuation.resume(returning: false); return }
                if finished.wait(timeout: .now() + 4) == .timedOut {
                    if process.isRunning { process.terminate() }
                    if finished.wait(timeout: .now() + .milliseconds(300)) == .timedOut, process.isRunning {
                        kill(process.processIdentifier, SIGKILL)
                    }
                    continuation.resume(returning: false)
                } else {
                    continuation.resume(returning: process.terminationReason == .exit && process.terminationStatus == 0)
                }
            }
        }
    }
}
