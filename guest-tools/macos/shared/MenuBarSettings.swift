// What MacMulator Battery, MacMulator Sensors and MacMulator Tools.app share: which items of the menu bar the user
// wants, in the preferences of MacMulator Tools.app, and in which VMs they are of use. Public API only: MacMulator
// Tools are also in the App Store flavor, which builds them without ENTHUSIAST.

import Foundation

enum MenuBarItem: String, CaseIterable {
    case battery
    case sensors

    /// Of its launchd job, which starts it at login, and of its app
    var label: String {
        switch self {
        case .battery: "it.valedev.MacMulator.tools.battery"
        case .sensors: "it.valedev.MacMulator.tools.sensorsmenu"
        }
    }

    private var key: String {
        switch self {
        case .battery: "ShowBattery"
        case .sensors: "ShowSensors"
        }
    }

    /// Shown unless the user hid it: from its menu, by dragging it out of the menu bar, or in MacMulator Tools.app
    var isShown: Bool {
        CFPreferencesAppSynchronize(MenuBarSettings.domain)
        return CFPreferencesCopyAppValue(key as CFString, MenuBarSettings.domain) as? Bool ?? true
    }

    func setShown(_ shown: Bool) {
        CFPreferencesSetAppValue(key as CFString, shown as CFBoolean, MenuBarSettings.domain)
        CFPreferencesAppSynchronize(MenuBarSettings.domain)
        DistributedNotificationCenter.default().postNotificationName(MenuBarSettings.changed, object: nil, userInfo: nil,
                                                                     deliverImmediately: true)
    }

    enum Availability: Equatable {
        case available
        /// Intel Qemu VMs: in the Enthusiast flavor macOS shows the battery and the sensors of the Mac itself, from the
        /// SMC plugin of OpenCore; the App Store flavor has no Intel macOS VMs
        case shownByMacOS
        /// The App Store flavor does not get temperatures and fans from the Mac
        case notInThisEdition
    }

    var availability: Availability {
        guard MenuBarSettings.isAppleVM else { return .shownByMacOS }
        #if ENTHUSIAST
            return .available
        #else
            return self == .sensors ? .notInThisEdition : .available
        #endif
    }
}

enum MenuBarSettings {
    /// The bundle identifier of MacMulator Tools.app
    static let domain = "it.valedev.MacMulator.tools.settings" as CFString
    /// Posted, to the apps of the user, when an item is shown or hidden
    static let changed = Notification.Name("it.valedev.MacMulator.tools.menuBarChanged")

    /// Apple VMs have hw.model VirtualMac*, Intel Qemu VMs the model of the Mac. MACMULATOR_GUEST=apple or intel, for
    /// testing on a Mac
    static var isAppleVM: Bool {
        if let guest = ProcessInfo.processInfo.environment["MACMULATOR_GUEST"] {
            return guest == "apple"
        }
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return false }
        var model = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &model, &size, nil, 0) == 0 else { return false }
        return String(cString: model).hasPrefix("VirtualMac")
    }
}
