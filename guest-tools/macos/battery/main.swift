// MacMulator Battery: shows in the menu bar of a macOS VM the battery of the Mac that runs it, with an icon like the one
// of macOS, which has none to show in a VM. It only uses public API: MacMulator Tools are also in the App Store flavor.

import AppKit

RenderBoxDefaults.update()
MenuBarPresence.exitIfHidden(.battery)

let application = NSApplication.shared
let batteryMenu = BatteryMenu()
application.delegate = batteryMenu
application.setActivationPolicy(.accessory)
application.run()
