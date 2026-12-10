//
//  HostMachineDetails.swift
//  MacMulator
//
//  Created by Vale on 24/02/22.
//

import Foundation
import IOKit

class HostMachineDetails {
    let model: String?
    let platformUUID: String?
    let serialNumber: String?

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }

        func property(_ key: String) -> CFTypeRef? {
            guard service != IO_OBJECT_NULL else { return nil }
            return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }

        model = (property("model") as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        platformUUID = property(kIOPlatformUUIDKey) as? String
        serialNumber = property(kIOPlatformSerialNumberKey) as? String
    }
}
