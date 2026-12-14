//
//  HostSensorsPublisher+Qemu.swift
//  MacMulator
//

import Foundation

extension HostSensorsPublisher {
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
}
