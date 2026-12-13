// The menu bar item, and its menu: the panel of the sensors, then where they come from, and Quit.

import AppKit

final class SensorsMenu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let presence = MenuBarPresence(item: .sensors)
    private var statusItem: NSStatusItem { presence.statusItem }
    private let menu = NSMenu()
    private var sensors: HostSensors?
    private var sensorsView: SensorsView?
    private var watcher: SensorsFileWatcher?

    func applicationDidFinishLaunching(_: Notification) {
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        let symbol = ["thermometer.medium", "thermometer"].lazy
            .compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: NSLocalizedString("sensors", comment: "")) }.first
        symbol?.isTemplate = true
        statusItem.button?.image = symbol

        watcher = SensorsFileWatcher { [weak self] in self?.refresh() }
        refresh()
    }

    private func refresh() {
        let latest = HostSensors.read()
        guard latest != sensors else { return }
        let layoutChanged = latest?.layout != sensors?.layout
        sensors = latest
        presence.setHasContent(latest != nil)
        if let latest, !layoutChanged {
            sensorsView?.update(latest)
        } else {
            rebuildMenu()
        }
    }

    func menuNeedsUpdate(_: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        sensorsView = nil
        guard let sensors else { return }

        // The menu has to fit in the screen, with the menu bar and its other items
        let screenHeight = (statusItem.button?.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        let view = SensorsView(sensors: sensors, maximumHeight: max(200, screenHeight - 160))
        let panel = NSMenuItem()
        panel.view = view
        menu.addItem(panel)
        sensorsView = view

        menu.addItem(.separator())
        let source = NSMenuItem(title: NSLocalizedString("fromMac", comment: ""), action: nil, keyEquivalent: "")
        source.isEnabled = false
        menu.addItem(source)
        let quit = NSMenuItem(title: NSLocalizedString("quit", comment: ""), action: #selector(MenuBarPresence.hide), keyEquivalent: "")
        quit.target = presence
        menu.addItem(quit)
    }
}
