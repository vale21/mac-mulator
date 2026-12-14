//
//  HostSensorsPublisher+Virtualization.swift
//  MacMulator
//

import Foundation
import Virtualization

extension HostSensorsPublisher {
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
}
