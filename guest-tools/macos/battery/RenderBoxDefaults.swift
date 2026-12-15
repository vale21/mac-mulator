// In Intel macOS VMs with Apple paravirtualized graphics (apple-gfx-pci), the Metal driver of the guest has no GPU slice
// for the shader archives that RenderBox, under SwiftUI, loads: +[MTLLoader sliceIDForDevice:...] fails an assertion and
// the app aborts, e.g. the Battery pane of System Settings. RenderBox skips its archive, and compiles the shaders
// itself, with RBUseBinaryArchive = NO in the global preferences, which it reads when RBAllowDebuggingDefaults is set
// there too: MacMulator Battery, which every user starts at login, sets both for the apps started after it. Public API
// only: it is a preference of the user. It removes them again when the VM no longer has that GPU.

import Foundation
import IOKit

enum RenderBoxDefaults {
    /// In the defaults of MacMulator Battery: the global preferences are ours to remove
    private static let setKey = "SetRenderBoxDefaults"

    static func update() {
        if isNeeded {
            set(kCFBooleanTrue, kCFBooleanFalse)
            UserDefaults.standard.set(true, forKey: setKey)
        } else if UserDefaults.standard.bool(forKey: setKey) {
            set(nil, nil)
            UserDefaults.standard.removeObject(forKey: setKey)
        }
    }

    /// nil removes the key
    private static func set(_ allowDebuggingDefaults: CFBoolean?, _ useBinaryArchive: CFBoolean?) {
        for (key, value) in [("RBAllowDebuggingDefaults", allowDebuggingDefaults), ("RBUseBinaryArchive", useBinaryArchive)] {
            CFPreferencesSetValue(key as CFString, value, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
                                  kCFPreferencesAnyHost)
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private static var isNeeded: Bool {
        #if arch(x86_64)
            return hasParavirtualizedGPU
        #else
            // Apple VMs: the archives of RenderBox work there
            return false
        #endif
    }

    /// The accelerator of apple-gfx-pci names its Metal driver, AppleParavirtGPUMetal
    private static var hasParavirtualizedGPU: Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(mach_port_t(MACH_PORT_NULL), IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }
        var found = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            let name = IORegistryEntryCreateCFProperty(service, "MetalPluginName" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            found = found || name?.hasPrefix("AppleParavirtGPU") == true
            IOObjectRelease(service)
        }
        return found
    }
}
