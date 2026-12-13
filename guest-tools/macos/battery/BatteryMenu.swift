// The menu bar item, and its menu.

import AppKit

final class BatteryMenu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let showPercentageKey = "ShowPercentage"

    private let presence = MenuBarPresence(item: .battery)
    private var statusItem: NSStatusItem { presence.statusItem }
    private let menu = NSMenu()
    private var battery: HostBattery?
    private var watcher: SensorsFileWatcher?

    func applicationDidFinishLaunching(_: Notification) {
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageRight
        // The digits keep their width, so that the item does not move at every change
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)

        watcher = SensorsFileWatcher { [weak self] in self?.refresh() }
        refresh()
    }

    private func refresh() {
        let latest = HostBattery.systemHasBattery && !ignoresSystemBattery ? nil : HostBattery.read()
        guard latest != battery else { return }
        battery = latest
        update()
    }

    /// For testing on a Mac that has a battery
    private let ignoresSystemBattery = ProcessInfo.processInfo.environment["MACMULATOR_IGNORE_SYSTEM_BATTERY"] != nil

    private var showsPercentage: Bool {
        UserDefaults.standard.bool(forKey: Self.showPercentageKey)
    }

    private func update() {
        if let battery, let button = statusItem.button {
            button.image = BatteryIcon.image(for: battery)
            button.title = showsPercentage ? Self.percentage(battery) + " " : ""
            button.setAccessibilityLabel(Self.localized("battery") + ", " + Self.percentage(battery) + ", " + Self.status(battery))
        }
        presence.setHasContent(battery != nil)
        rebuildMenu()
    }

    func menuNeedsUpdate(_: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        guard let battery else { return }

        let header = NSMenuItem()
        header.view = HeaderView(title: Self.localized("battery"), value: Self.percentage(battery))
        menu.addItem(header)
        addInformation(String(format: Self.localized("powerSource"), Self.localized(battery.isOnAC ? "powerAdapter" : "battery")))
        addInformation(Self.status(battery))
        menu.addItem(.separator())

        let percentage = NSMenuItem(title: Self.localized("showPercentage"), action: #selector(togglePercentage), keyEquivalent: "")
        percentage.target = self
        percentage.state = showsPercentage ? .on : .off
        menu.addItem(percentage)
        menu.addItem(.separator())
        addInformation(Self.localized("fromMac"))
        let quit = NSMenuItem(title: Self.localized("quit"), action: #selector(MenuBarPresence.hide), keyEquivalent: "")
        quit.target = presence
        menu.addItem(quit)
    }

    private func addInformation(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @objc private func togglePercentage() {
        UserDefaults.standard.set(!showsPercentage, forKey: Self.showPercentageKey)
        update()
    }

    private static func percentage(_ battery: HostBattery) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        return formatter.string(from: NSNumber(value: Double(battery.percent) / 100)) ?? "\(battery.percent)%"
    }

    private static func status(_ battery: HostBattery) -> String {
        switch battery.state {
        case .charged:
            return localized("charged")
        case .notCharging:
            return localized("notCharging")
        case .charging:
            guard let minutes = battery.minutesToFull, minutes > 0 else { return localized("charging") }
            return String(format: localized("untilFull"), time(minutes))
        case .discharging:
            guard let minutes = battery.minutesToEmpty, minutes > 0 else { return localized("calculating") }
            return String(format: localized("remaining"), time(minutes))
        }
    }

    private static func time(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private static func localized(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }
}

/// The first line of the menu: "Battery" on the left, the level on the right
private final class HeaderView: NSView {
    init(title: String, value: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        autoresizingMask = .width

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let valueLabel = NSTextField(labelWithString: value)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, valueLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
