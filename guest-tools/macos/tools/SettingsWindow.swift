// The window of MacMulator Tools.app: a switch for each item of the menu bar, to show again the ones that the user hid.
// Where an item is of no use (MenuBarItem.availability) its switch is off and dimmed, with the reason under it.

import AppKit

final class SettingsWindow: NSWindowController {
    private var switches: [MenuBarItem: NSSwitch] = [:]

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200), styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "MacMulator Tools"
        super.init(window: window)
        window.contentView = contentView()
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        window.center()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(refresh), name: MenuBarSettings.changed,
                                                            object: nil)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func contentView() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let name = NSTextField(labelWithString: "MacMulator Tools")
        name.font = .systemFont(ofSize: 17, weight: .bold)
        let version = NSTextField(labelWithString: String(format: Self.localized("version"), Self.version))
        version.textColor = .secondaryLabelColor
        let titles = NSStackView(views: [name, version])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 2
        let header = NSStackView(views: [icon, titles])
        header.spacing = 12

        let section = NSTextField(labelWithString: Self.localized("menuBar"))
        section.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)

        var views: [NSView] = [header, section]
        views += MenuBarItem.allCases.map(row)
        if #available(macOS 26, *) {
            views.append(Self.note(Self.localized("systemSettings")))
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.setCustomSpacing(20, after: header)
        stack.setCustomSpacing(8, after: section)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        for view in views.dropFirst(2) {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }
        stack.widthAnchor.constraint(equalToConstant: 460).isActive = true
        return stack
    }

    /// The name and what it shows on the left, the switch on the right
    private func row(_ item: MenuBarItem) -> NSView {
        let title = NSTextField(labelWithString: Self.localized("\(item.rawValue).title"))
        let detail: String = switch item.availability {
        case .available: Self.localized("\(item.rawValue).detail")
        case .shownByMacOS: Self.localized("shownByMacOS")
        case .notInThisEdition: Self.localized("notInThisEdition")
        }
        let texts = NSStackView(views: [title, Self.note(detail)])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        let toggle = NSSwitch()
        toggle.target = self
        toggle.action = #selector(toggled)
        toggle.tag = MenuBarItem.allCases.firstIndex(of: item) ?? 0
        toggle.isEnabled = item.availability == .available
        toggle.setAccessibilityLabel(title.stringValue)
        switches[item] = toggle
        if !toggle.isEnabled {
            title.textColor = .disabledControlTextColor
        }

        let row = NSStackView(views: [texts, toggle])
        row.alignment = .centerY
        row.distribution = .fill
        texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        return row
    }

    private static func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 340
        return label
    }

    @objc private func refresh() {
        for (item, toggle) in switches {
            toggle.state = item.availability == .available && item.isShown ? .on : .off
        }
    }

    @objc private func toggled(_ toggle: NSSwitch) {
        let item = MenuBarItem.allCases[toggle.tag]
        let shown = toggle.state == .on
        item.setShown(shown)
        // Hidden, the app has quit: launchd only starts it again at login
        if shown {
            Self.start(item)
        }
    }

    /// Starts the launchd job of the item in the session of the user, and loads it first if it is not loaded
    private static func start(_ item: MenuBarItem) {
        let domain = "gui/\(getuid())"
        if launchctl(["kickstart", "\(domain)/\(item.label)"]) != 0 {
            _ = launchctl(["bootstrap", domain, "/Library/LaunchAgents/\(item.label).plist"])
        }
    }

    private static func launchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// The version of the tools, the one that MacMulator shows
    private static var version: String {
        let file = "/Library/Application Support/MacMulator Tools/VERSION"
        let installed = (try? String(contentsOfFile: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return installed ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private static func localized(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }
}
