//
//  HostSensorsPublisher.swift
//  MacMulator
//
//  Sends the sensors of the Mac to a running Apple VM, over a vsock connection that the MacMulator Tools of the guest
//  accept. The guest decides what to do with them (the Linux tools turn the battery into a virtual one).
//

import Foundation
import IOKit.ps
import Virtualization

final class HostSensorsPublisher {
    static let interval: TimeInterval = 5

    /// On unless it was turned off with the preference
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS) as? Bool ?? true
    }

    private let socketDevice: () -> VZVirtioSocketDevice?
    private let isRunning: () -> Bool
    private let reader = HostSensorsReader()
    private let queue = DispatchQueue(label: "it.valedev.MacMulator.hostSensors", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var connection: VZVirtioSocketConnection?
    private var isConnecting = false
    private var powerSourceChanges: CFRunLoopSource?

    init(socketDevice: @escaping () -> VZVirtioSocketDevice?, isRunning: @escaping () -> Bool) {
        self.socketDevice = socketDevice
        self.isRunning = isRunning
    }

    deinit {
        stop()
    }

    /// Does nothing if the sharing is off, or already running
    func start() {
        guard Self.isEnabled, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: Self.interval)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
        watchPowerSourceChanges()
    }

    func stop() {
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
            let payload = Array((self?.reader.read().serialized() ?? "").utf8)
            let written = payload.withUnsafeBytes { write(descriptor, $0.baseAddress, payload.count) }
            if written != payload.count {
                // The guest closed the connection (it restarted, or its tools were removed): connect again
                DispatchQueue.main.async {
                    if self?.connection?.fileDescriptor == descriptor {
                        self?.connection?.close()
                        self?.connection = nil
                    }
                }
            }
        }
    }

    private func connect() {
        guard !isConnecting, let device = socketDevice() else { return }
        isConnecting = true
        device.connect(toPort: MacMulatorConstants.MACMULATOR_SENSORS_VSOCK_PORT) { [weak self] result in
            guard let self else { return }
            isConnecting = false
            // Without the tools the guest refuses it: it is tried again at the next tick
            if case let .success(connection) = result, timer != nil {
                var noSigPipe: Int32 = 1
                setsockopt(connection.fileDescriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
                self.connection = connection
                tick()
            }
        }
    }
}
