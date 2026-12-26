import Foundation
import BudsProtocol
import IOBluetooth

/// Thin IOBluetooth wrapper around the earbuds' RFCOMM control channel.
/// Delegate callbacks hop to the main queue in order; all state is touched on the main thread.
final class RFCOMMTransport: NSObject, IOBluetoothRFCOMMChannelDelegate {
    enum Event {
        case opened
        case closed
        case data([UInt8])
        case failed(String)
    }

    /// Custom service UUID advertised by the earbuds next to the "miwear" SDP service name.
    static let serviceUUID = "df21fe2c-2515-4fdb-8886-f12c4d67927c"
    static let serviceName = "miwear"
    static let fallbackChannelID: BluetoothRFCOMMChannelID = 28
    private static let liteServiceUUID = "0000fd2d-0000-1000-8000-00805f9b34fb"
    private var isLite = false
    private var fallbackChannelID: BluetoothRFCOMMChannelID { isLite ? 29 : Self.fallbackChannelID }

    var onEvent: ((Event) -> Void)?

    private(set) var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var sdpTimeout: Timer?
    private let discovery = DiscoveryAttempt()
    // The SDK promises completion for a successfully started query but does not document
    // retaining the target. Keep each target alive even when its attempt has been abandoned.
    private var discoveryReceivers: [UUID: SDPReceiver] = [:]
    private(set) var isOpening = false

    var isOpen: Bool { channel != nil && !isOpening }

    /// Paired devices whose name looks like a REDMI Buds model, with their connection state.
    static func pairedBuds() -> [(device: IOBluetoothDevice, candidate: DeviceCandidate)] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return devices.compactMap { device in
            guard let name = device.name, BudsModel.isRedmiBuds(name: name) else { return nil }
            return (device, DeviceCandidate(id: device.addressString ?? name, name: name, isConnected: device.isConnected()))
        }
    }

    func connect(to device: IOBluetoothDevice, model: BudsModel.Identifier) {
        guard !isOpening, channel == nil else { return }
        self.device = device
        isLite = model == .buds6Lite
        isOpening = true
        Log.transport.info("Looking up SDP records for \(device.name ?? "?", privacy: .public)")

        let attempt = discovery.begin()
        let receiver = SDPReceiver { [weak self] device, status in
            onMain {
                guard let self else { return }
                self.discoveryReceivers.removeValue(forKey: attempt)
                self.handleSDPComplete(device, status: status, attempt: attempt)
            }
        }
        discoveryReceivers[attempt] = receiver
        let status = device.performSDPQuery(receiver)
        // A synchronous completion may already have claimed this attempt.
        guard discovery.isCurrent(attempt) else { return }
        if status != kIOReturnSuccess {
            discoveryReceivers.removeValue(forKey: attempt)
            Log.transport.error("SDP query failed to start (\(status)); using channel \(self.fallbackChannelID)")
            guard discovery.claim(attempt) else { return }
            openChannel(fallbackChannelID)
            return
        }
        sdpTimeout?.invalidate()
        sdpTimeout = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
            guard let self, self.discovery.claim(attempt), self.isOpening, self.channel == nil else { return }
            Log.transport.error("SDP query timed out; using channel \(self.fallbackChannelID)")
            self.openChannel(self.fallbackChannelID)
        }
    }

    private func handleSDPComplete(_ device: IOBluetoothDevice!, status: IOReturn, attempt: UUID) {
        guard isOpening, channel == nil, let device, device === self.device, discovery.claim(attempt) else { return }
        sdpTimeout?.invalidate()
        let fallback = fallbackChannelID
        let channelID = status == kIOReturnSuccess ? controlChannelID(in: device) : nil
        if channelID == nil {
            Log.transport.error("SDP lookup yielded no control channel (status \(status)); using channel \(fallback)")
        }
        openChannel(channelID ?? fallback)
    }

    private func controlChannelID(in device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID? {
        let uuidBytes = UUID(uuidString: isLite ? Self.liteServiceUUID : Self.serviceUUID).map { u -> [UInt8] in
            withUnsafeBytes(of: u.uuid) { Array($0) }
        } ?? []
        let uuid = uuidBytes.withUnsafeBufferPointer {
            IOBluetoothSDPUUID(bytes: $0.baseAddress, length: $0.count)
        }
        let records = (device.services as? [IOBluetoothSDPServiceRecord]) ?? []
        for record in records {
            Log.transport.debug("SDP service: \(record.getServiceName() ?? "<unnamed>", privacy: .public)")
        }
        let match = (isLite ? nil : records.first { $0.getServiceName() == Self.serviceName })
            ?? records.first { $0.hasService(from: [uuid]) }
        guard let match else { return nil }
        var id: BluetoothRFCOMMChannelID = 0
        guard match.getRFCOMMChannelID(&id) == kIOReturnSuccess, id != 0 else { return nil }
        Log.transport.info("SDP resolved control channel \(id)")
        return id
    }

    private func openChannel(_ id: BluetoothRFCOMMChannelID) {
        guard let device else { return }
        var newChannel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&newChannel, withChannelID: id, delegate: self)
        if status != kIOReturnSuccess || newChannel == nil {
            isOpening = false
            Log.transport.error("openRFCOMMChannelAsync failed: \(status)")
            onEvent?(.failed(tr("Could not open the control channel (error %d).", status)))
            return
        }
        channel = newChannel
        Log.transport.info("Opening RFCOMM channel \(id)")
    }

    func disconnect() {
        discovery.cancel()
        sdpTimeout?.invalidate()
        isOpening = false
        if let channel {
            self.channel = nil
            channel.setDelegate(nil)
            _ = channel.close()
        }
    }

    @discardableResult
    func write(_ frame: [UInt8]) -> Bool {
        guard let channel, !isOpening else { return false }
        var bytes = frame
        let status = bytes.withUnsafeMutableBytes { raw in
            channel.writeSync(raw.baseAddress, length: UInt16(raw.count))
        }
        if status != kIOReturnSuccess {
            Log.transport.error("Write failed: \(status)")
            return false
        }
        return true
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    /// Every callback takes the same FIFO hop. Handling some of them synchronously would let the
    /// earbuds' first frame overtake the open completion, and its reply would be dropped.
    /// Callbacks from a channel that has been replaced or closed are ignored.
    private func enqueue(from source: IOBluetoothRFCOMMChannel?, _ work: @escaping (RFCOMMTransport) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let source, source === self.channel else { return }
            work(self)
        }
    }

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        enqueue(from: rfcommChannel) { $0.handleOpenComplete(status: error) }
    }

    private func handleOpenComplete(status error: IOReturn) {
        isOpening = false
        if error == kIOReturnSuccess {
            Log.transport.info("RFCOMM channel open")
            onEvent?(.opened)
        } else {
            Log.transport.error("RFCOMM open failed: \(error)")
            channel = nil
            onEvent?(.failed(tr("Could not open the control channel (error %d).", error)))
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        // Copy now: the buffer is only valid during the callback.
        let bytes = [UInt8](UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self), count: dataLength))
        enqueue(from: rfcommChannel) { $0.onEvent?(.data(bytes)) }
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        enqueue(from: rfcommChannel) { transport in
            Log.transport.info("RFCOMM channel closed")
            transport.channel = nil
            transport.isOpening = false
            transport.onEvent?(.closed)
        }
    }
}

/// Exactly one SDP completion, start failure, or timeout can open the channel.
final class DiscoveryAttempt {
    private var current: UUID?
    func begin() -> UUID { let id = UUID(); current = id; return id }
    func isCurrent(_ id: UUID) -> Bool { current == id }
    func claim(_ id: UUID) -> Bool {
        guard isCurrent(id) else { return false }
        current = nil
        return true
    }
    func cancel() { current = nil }
}

/// A separate Objective-C target for each asynchronous query; its closure captures the attempt
/// at registration rather than reading whichever attempt happens to be active at callback time.
private final class SDPReceiver: NSObject {
    let completion: (IOBluetoothDevice?, IOReturn) -> Void
    init(_ completion: @escaping (IOBluetoothDevice?, IOReturn) -> Void) { self.completion = completion }
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        completion(device, status)
    }
}
