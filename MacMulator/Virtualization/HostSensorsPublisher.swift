//
//  HostSensorsPublisher.swift
//  MacMulator
//
//  Sends the sensors of the Mac to a running VM, over a connection that the MacMulator Tools of the guest accept: a
//  vsock port in Apple VMs, a virtio serial port (a unix socket of Qemu) in Qemu VMs. The guest decides what to do with
//  them (the Linux tools turn the battery into a virtual one).
//

import Foundation
import IOKit.ps
import Virtualization

final class HostSensorsPublisher {
    static let interval: TimeInterval = 5
    /// How long a write waits for a guest that does not read, before the snapshot is dropped
    private static let writeTimeout: TimeInterval = 1

    /// On unless it was turned off with the preference
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS) as? Bool ?? true
    }

    struct Connection {
        let fileDescriptor: Int32
        let close: () -> Void
    }

    /// Opens a connection and gives it back on the main queue, or nil if the guest does not accept it (yet)
    typealias Connector = (@escaping (Connection?) -> Void) -> Void

    private enum WriteResult {
        case written
        /// The guest does not read: the connection is good, and the next snapshot replaces this one
        case dropped
        case failed
    }

    private let connector: Connector
    private let isRunning: () -> Bool
    private let reader = HostSensorsReader()
    private let queue = DispatchQueue(label: "it.valedev.MacMulator.hostSensors", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var connection: Connection?
    private var isConnecting = false
    private var powerSourceChanges: CFRunLoopSource?

    init(connector: @escaping Connector, isRunning: @escaping () -> Bool) {
        self.connector = connector
        self.isRunning = isRunning
    }

    /// For Apple VMs, on the vsock port of the MacMulator Tools
    convenience init(socketDevice: @escaping () -> VZVirtioSocketDevice?, isRunning: @escaping () -> Bool) {
        self.init(connector: { completion in
            guard let device = socketDevice() else {
                completion(nil)
                return
            }
            device.connect(toPort: MacMulatorConstants.MACMULATOR_SENSORS_VSOCK_PORT) { result in
                guard case let .success(connection) = result else {
                    // Without the tools the guest refuses it
                    completion(nil)
                    return
                }
                completion(Connection(fileDescriptor: connection.fileDescriptor, close: { connection.close() }))
            }
        }, isRunning: isRunning)
    }

    /// For Qemu VMs, on the unix socket of the virtio serial port that Qemu listens on
    convenience init(unixSocketPath: String, isRunning: @escaping () -> Bool) {
        self.init(connector: { completion in
            DispatchQueue.global(qos: .utility).async {
                let descriptor = HostSensorsPublisher.connectToUnixSocket(unixSocketPath)
                DispatchQueue.main.async {
                    completion(descriptor.map { descriptor in Connection(fileDescriptor: descriptor, close: { close(descriptor) }) })
                }
            }
        }, isRunning: isRunning)
    }

    deinit {
        stop()
    }

    /// Does nothing if the sharing is off, or already running
    func start() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.start() }
            return
        }
        guard Self.isEnabled, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: Self.interval)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
        watchPowerSourceChanges()
    }

    func stop() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.stop() }
            return
        }
        timer?.cancel()
        timer = nil
        if let powerSourceChanges {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSourceChanges, .commonModes)
            self.powerSourceChanges = nil
        }
        connection?.close()
        connection = nil
        isConnecting = false
    }

    /// Plugging or unplugging the charger, or a change of the charge, is sent at once and not at the next tick
    private func watchPowerSourceChanges() {
        guard powerSourceChanges == nil else { return }
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<HostSensorsPublisher>.fromOpaque(context).takeUnretainedValue().tick()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSourceChanges = source
        }
    }

    private func tick() {
        // A paused or stopping VM does not read the connection, which would fill up
        guard isRunning() else { return }
        guard let connection else {
            connect()
            return
        }
        let descriptor = connection.fileDescriptor
        queue.async { [weak self] in
            // The reading may take a while on a Mac with many SMC keys, so it is off the main thread
            guard let self else { return }
            // The empty line ends what is left of a snapshot dropped halfway: the header comes on a line of its own
            let result = Self.write(Array(("\n" + reader.read().serialized()).utf8), to: descriptor)
            if result == .failed {
                // The guest closed the connection (it restarted, or its tools were removed): connect again
                DispatchQueue.main.async {
                    if self.connection?.fileDescriptor == descriptor {
                        self.connection?.close()
                        self.connection = nil
                    }
                }
            }
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        isConnecting = true
        connector { [weak self] connection in
            guard let self else {
                connection?.close()
                return
            }
            isConnecting = false
            // It is tried again at the next tick; a stop that came meanwhile closes it
            guard let connection, timer != nil else {
                connection?.close()
                return
            }
            var noSigPipe: Int32 = 1
            setsockopt(connection.fileDescriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            self.connection = connection
            tick()
        }
    }

    // MARK: - Sockets

    private static func connectToUnixSocket(_ path: String) -> Int32? {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else {
            close(descriptor)
            return nil
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            _ = path.withCString { strncpy(buffer.baseAddress!.assumingMemoryBound(to: CChar.self), $0, capacity - 1) }
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        // Not blocking: Qemu stops reading while the guest has the port closed, and a write must not wait for it
        guard connected == 0, fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK) == 0 else {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    /// Waits for the guest to make room for the whole snapshot, then gives up on the rest of it. A guest that does not
    /// read (the tools are not running) is not an error: the connection stays
    private static func write(_ payload: [UInt8], to descriptor: Int32) -> WriteResult {
        var offset = 0
        let deadline = Date().addingTimeInterval(writeTimeout)
        while offset < payload.count {
            let count = payload[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count > 0 {
                offset += count
            } else if count < 0, errno == EAGAIN || errno == EINTR {
                guard Date() < deadline else { return .dropped }
                var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
                poll(&pollDescriptor, 1, 100)
            } else {
                return .failed
            }
        }
        return .written
    }
}
