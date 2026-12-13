// MacMulator Sensors: shows in the menu bar of an Apple VM the temperatures and the fans of the Mac that runs it, which
// MacMulator only sends in the Enthusiast flavor, the only one that builds this app. Intel Qemu VMs don't need it:
// macOS finds them in the SMC (docs/host-sensors.md).

import AppKit

if MenuBarItem.sensors.availability != .available {
    exit(0)
}

MenuBarPresence.exitIfHidden(.sensors)

let application = NSApplication.shared
let sensorsMenu = SensorsMenu()
application.delegate = sensorsMenu
application.setActivationPolicy(.accessory)
application.run()
