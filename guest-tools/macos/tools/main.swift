// MacMulator Tools.app, in /Applications of the VM: shows again the items of the menu bar that the user hid, as they
// have no other place to come back from. Built with ENTHUSIAST in that flavor.

import AppKit

final class ToolsApplication: NSObject, NSApplicationDelegate {
    private var window: SettingsWindow?

    func applicationDidFinishLaunching(_: Notification) {
        let window = SettingsWindow()
        window.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }
}

let application = NSApplication.shared
let delegate = ToolsApplication()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.mainMenu = {
    // Quit, Close and Copy, which an app without a nib would not have
    let menu = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: NSLocalizedString("quit", comment: ""), action: #selector(NSApplication.terminate), keyEquivalent: "q")
    appItem.submenu = appMenu
    menu.addItem(appItem)
    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: NSLocalizedString("window", comment: ""))
    windowMenu.addItem(withTitle: NSLocalizedString("close", comment: ""), action: #selector(NSWindow.performClose), keyEquivalent: "w")
    windowItem.submenu = windowMenu
    menu.addItem(windowItem)
    return menu
}()

application.run()
