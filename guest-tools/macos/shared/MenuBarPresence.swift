// Shows the item of an app in the menu bar while it has something to show and the user wants it, and quits the app when
// the user hides it: with its Quit item, by dragging it out of the menu bar with ⌘, or in MacMulator Tools.app, which
// starts it again through launchd. In VMs where the item is of no use (MenuBarItem.availability) the setting does not
// apply, as MacMulator Tools.app can't change it there.

import AppKit

final class MenuBarPresence: NSObject {
    let item: MenuBarItem
    let statusItem: NSStatusItem
    private var hasContent = false
    private var visibility: NSKeyValueObservation?

    private var followsSetting: Bool {
        item.availability == .available
    }

    /// Before NSApplication runs: launchd does not start the app again after a successful exit
    static func exitIfHidden(_ item: MenuBarItem) {
        if item.availability == .available, !item.isShown {
            exit(0)
        }
    }

    init(item: MenuBarItem) {
        self.item = item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.autosaveName = item.label
        statusItem.isVisible = false
        guard followsSetting else { return }
        statusItem.behavior = .removalAllowed
        visibility = statusItem.observe(\.isVisible) { [weak self] statusItem, _ in
            // Hidden by the user, not by the app
            guard let self, !statusItem.isVisible, hasContent else { return }
            hide()
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(settingChanged),
                                                            name: MenuBarSettings.changed, object: nil)
    }

    func setHasContent(_ hasContent: Bool) {
        self.hasContent = hasContent
        statusItem.isVisible = hasContent
    }

    /// The Quit item of the menu
    @objc func hide() {
        if followsSetting {
            item.setShown(false)
        }
        NSApp.terminate(nil)
    }

    @objc private func settingChanged() {
        if !item.isShown {
            hasContent = false
            NSApp.terminate(nil)
        }
    }
}
