//
//  VMToolbar.swift
//  MacMulator
//
//  Created by Vale on 19/12/2026.
//

import Cocoa

enum VMToolbarMode: String {
    case docked
    case floating
}

enum VMToolbarPreferences {
    static var mode: VMToolbarMode {
        get {
            VMToolbarMode(rawValue: UserDefaults.standard.string(forKey: MacMulatorConstants.PREFERENCE_KEY_VM_TOOLBAR_MODE) ?? "") ?? .docked
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: MacMulatorConstants.PREFERENCE_KEY_VM_TOOLBAR_MODE)
            NotificationCenter.default.post(name: MacMulatorConstants.VM_TOOLBAR_CHANGED_NOTIFICATION, object: nil)
        }
    }

    static var isHidden: Bool {
        get {
            UserDefaults.standard.bool(forKey: MacMulatorConstants.PREFERENCE_KEY_VM_TOOLBAR_HIDDEN)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: MacMulatorConstants.PREFERENCE_KEY_VM_TOOLBAR_HIDDEN)
            NotificationCenter.default.post(name: MacMulatorConstants.VM_TOOLBAR_CHANGED_NOTIFICATION, object: nil)
        }
    }
}

final class VMToolbar: NSObject {
    static let width: CGFloat = 48

    private let virtualMachine: VirtualMachine
    private let stackView = NSStackView()
    private var dockedBackground = NSView()
    private let floatingContent = ArrowCursorView()
    private var floatingBackground: NSView = NSVisualEffectView()
    private var guestDockedLeading: NSLayoutConstraint?
    private var guestFloatingLeading: NSLayoutConstraint?
    private var stackConstraints: [NSLayoutConstraint] = []
    private var observers: [NSObjectProtocol] = []
    private weak var guestView: NSView?
    private weak var container: NSView?
    private weak var host: RunningVMManagerViewController?
    private(set) var isDocked = false

    private lazy var pauseButton = makeButton("pause.fill", "VMToolbar.pause", #selector(pauseClicked(_:)))
    private lazy var stopButton = makeButton("power", "VMToolbar.stop", #selector(stopClicked(_:)))
    private lazy var usbButton = makeButton("cable.connector", "VMToolbar.usb", #selector(usbClicked(_:)))
    private lazy var sharedFoldersButton = makeButton("folder", "VMToolbar.sharedFolders", #selector(sharedFoldersClicked(_:)))
    private lazy var snapshotButton = makeButton("stopwatch", "VMToolbar.snapshot", #selector(snapshotClicked(_:)))
    private lazy var screenshotButton = makeButton("camera", "VMToolbar.screenshot", #selector(screenshotClicked(_:)))
    private lazy var sessionsButton = makeButton("terminal", "VMToolbar.sessions", #selector(sessionsClicked(_:)))
    private lazy var mouseCaptureButton: NSButton = {
        let button = makeButton("cursorarrow.click.2", "VMToolbar.captureMouse", #selector(mouseCaptureClicked(_:)))
        button.setButtonType(.pushOnPushOff)
        return button
    }()

    private lazy var fullScreenButton = makeButton("arrow.up.left.and.arrow.down.right", "VMToolbar.enterFullScreen", #selector(fullScreenClicked(_:)))
    private lazy var configureButton = makeButton("slider.horizontal.3", "VMToolbar.configure", #selector(configureClicked(_:)))
    private lazy var modeButton = makeButton("rectangle.on.rectangle", "VMToolbar.float", #selector(modeClicked(_:)))
    private lazy var floatingOnlySeparator = makeSeparator()

    init(virtualMachine: VirtualMachine, host: RunningVMManagerViewController) {
        self.virtualMachine = virtualMachine
        self.host = host
        super.init()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    var dockedWidth: CGFloat {
        isDocked ? VMToolbar.width : 0
    }

    func setFloatingToolbarHidden(_ hidden: Bool) {
        floatingBackground.isHidden = hidden
    }

    func install(in container: NSView, guestView: NSView) {
        self.guestView = guestView
        self.container = container
        setupStackView()
        setupDockedBackground(in: container)
        setupFloatingBackground()

        guestDockedLeading = guestView.leadingAnchor.constraint(equalTo: dockedBackground.trailingAnchor)
        guestFloatingLeading = guestView.leadingAnchor.constraint(equalTo: container.leadingAnchor)

        observers.append(NotificationCenter.default.addObserver(forName: MacMulatorConstants.VM_TOOLBAR_CHANGED_NOTIFICATION, object: nil, queue: .main) { [weak self] _ in
            self?.applyPreferences(resizingWindow: true)
        })
        observers.append(NotificationCenter.default.addObserver(forName: MacMulatorConstants.VM_MENUS_REFRESHED_NOTIFICATION, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })

        applyPreferences(resizingWindow: false)
        refresh()
    }

    func refresh() {
        let isFullScreen = guestView?.window?.styleMask.contains(.fullScreen) ?? false
        fullScreenButton.image = symbol(isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        setToolTip(fullScreenButton, isFullScreen ? "VMToolbar.exitFullScreen" : "VMToolbar.enterFullScreen")

        pauseButton.isHidden = !Utils.isPauseSupported(virtualMachine)
        let isMouseCaptureEnabled = host?.isMouseCaptureEnabled ?? false
        mouseCaptureButton.isHidden = !(host?.isMouseCaptureSupported ?? false)
        mouseCaptureButton.state = isMouseCaptureEnabled ? .on : .off
        mouseCaptureButton.contentTintColor = isMouseCaptureEnabled ? .controlAccentColor : nil
        setToolTip(mouseCaptureButton, isMouseCaptureEnabled ? "VMToolbar.stopCapturingMouse" : "VMToolbar.captureMouse")
        usbButton.isHidden = !Utils.isUSBImageAttachSupported(virtualMachine)
        sharedFoldersButton.isHidden = !Utils.isSharedFoldersSupported(virtualMachine)
        snapshotButton.isHidden = !Utils.areLiveSnapshotsSupported(virtualMachine)

        // The menu items describe the current VM: they apply to this toolbar only while its window is the main one
        guard let appDelegate = NSApp.delegate as? AppDelegate, appDelegate.rootController?.currentVm === virtualMachine else {
            return
        }
        pauseButton.isEnabled = isAvailable(appDelegate.pauseVMMenuItem)
        stopButton.isEnabled = isAvailable(appDelegate.stopVMMenuItem)
        usbButton.isEnabled = isAvailable(appDelegate.usbDevicesMenuItem)
        sharedFoldersButton.isEnabled = isAvailable(appDelegate.sharedFoldersMenuItem)
        snapshotButton.isEnabled = isAvailable(appDelegate.snapshotCreateMenuItem)
        screenshotButton.isEnabled = isAvailable(appDelegate.takeScreenshotMenuItem)
        configureButton.isEnabled = isAvailable(appDelegate.settingsMenuItem)

        let sessionItems = [appDelegate.openSSHSessionMenuItem, appDelegate.openTerminalSessionMenuItem].compactMap(\.self)
        sessionsButton.isHidden = sessionItems.allSatisfy(\.isHidden)
        sessionsButton.isEnabled = sessionItems.contains { isAvailable($0) }
    }

    @objc private func pauseClicked(_: NSButton) {
        perform((NSApp.delegate as? AppDelegate)?.pauseVMMenuItem)
    }

    @objc private func stopClicked(_: NSButton) {
        perform((NSApp.delegate as? AppDelegate)?.stopVMMenuItem)
    }

    @objc private func usbClicked(_ sender: NSButton) {
        popUp((NSApp.delegate as? AppDelegate)?.usbDevicesMenuItem.submenu, from: sender)
    }

    @objc private func sharedFoldersClicked(_ sender: NSButton) {
        popUp((NSApp.delegate as? AppDelegate)?.sharedFoldersMenuItem.submenu, from: sender)
    }

    @objc private func snapshotClicked(_: NSButton) {
        perform((NSApp.delegate as? AppDelegate)?.snapshotCreateMenuItem)
    }

    @objc private func screenshotClicked(_: NSButton) {
        perform((NSApp.delegate as? AppDelegate)?.takeScreenshotMenuItem)
    }

    @objc private func sessionsClicked(_ sender: NSButton) {
        guard let appDelegate = NSApp.delegate as? AppDelegate else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in [appDelegate.openSSHSessionMenuItem, appDelegate.openTerminalSessionMenuItem].compactMap(\.self) where !item.isHidden {
            let mirror = NSMenuItem(title: item.title, action: #selector(mirroredItemClicked(_:)), keyEquivalent: "")
            mirror.target = self
            mirror.representedObject = item
            mirror.isEnabled = isAvailable(item)
            menu.addItem(mirror)
        }
        popUp(menu, from: sender)
    }

    @objc private func mirroredItemClicked(_ sender: NSMenuItem) {
        perform(sender.representedObject as? NSMenuItem)
    }

    @objc private func mouseCaptureClicked(_: NSButton) {
        host?.toggleMouseCapture()
    }

    @objc private func fullScreenClicked(_: NSButton) {
        guestView?.window?.toggleFullScreen(nil)
    }

    @objc private func configureClicked(_: NSButton) {
        perform((NSApp.delegate as? AppDelegate)?.settingsMenuItem)
    }

    @objc private func modeClicked(_: NSButton) {
        VMToolbarPreferences.mode = VMToolbarPreferences.mode == .docked ? .floating : .docked
    }

    private func setupStackView() {
        stackView.orientation = .vertical
        stackView.alignment = .centerX
        stackView.spacing = 4
        stackView.translatesAutoresizingMaskIntoConstraints = false
        for view in [pauseButton, stopButton, makeSeparator(), usbButton, sharedFoldersButton, makeSeparator(), snapshotButton, screenshotButton, sessionsButton] {
            stackView.addView(view, in: .top)
        }
        for view in [floatingOnlySeparator, mouseCaptureButton, fullScreenButton, configureButton, makeSeparator(), modeButton] {
            stackView.addView(view, in: .bottom)
        }
    }

    private func setupDockedBackground(in container: NSView) {
        // Same background as the title bar: transparent over the window background from macOS 26, its own material before
        if #unavailable(macOS 26.0) {
            let effect = NSVisualEffectView()
            effect.material = .titlebar
            effect.blendingMode = .withinWindow
            effect.state = .followsWindowActiveState
            dockedBackground = effect
        }
        dockedBackground.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dockedBackground)
        NSLayoutConstraint.activate([
            dockedBackground.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dockedBackground.topAnchor.constraint(equalTo: container.topAnchor),
            dockedBackground.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            dockedBackground.widthAnchor.constraint(equalToConstant: VMToolbar.width),
        ])
    }

    private func setupFloatingBackground() {
        floatingContent.translatesAutoresizingMaskIntoConstraints = false
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = VMToolbar.width / 2
            glass.contentView = floatingContent
            floatingBackground = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = VMToolbar.width / 2
            effect.layer?.masksToBounds = true
            effect.appearance = NSAppearance(named: .darkAqua)
            effect.addSubview(floatingContent)
            floatingBackground = effect
        }
        floatingBackground.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            floatingContent.leadingAnchor.constraint(equalTo: floatingBackground.leadingAnchor),
            floatingContent.trailingAnchor.constraint(equalTo: floatingBackground.trailingAnchor),
            floatingContent.topAnchor.constraint(equalTo: floatingBackground.topAnchor),
            floatingContent.bottomAnchor.constraint(equalTo: floatingBackground.bottomAnchor),
            floatingBackground.widthAnchor.constraint(equalToConstant: VMToolbar.width),
        ])
    }

    private func showFloatingBackground(_ show: Bool) {
        guard let container else { return }
        if !show {
            floatingBackground.removeFromSuperview()
            return
        }
        guard floatingBackground.superview == nil else { return }
        container.addSubview(floatingBackground, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            floatingBackground.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            floatingBackground.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            floatingBackground.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor, constant: 12),
        ])
    }

    private func applyPreferences(resizingWindow: Bool) {
        let isHidden = VMToolbarPreferences.isHidden
        let mode = VMToolbarPreferences.mode
        let wasDocked = isDocked
        isDocked = !isHidden && mode == .docked

        dockedBackground.isHidden = !isDocked
        showFloatingBackground(!isHidden && mode == .floating)
        floatingOnlySeparator.isHidden = isDocked

        NSLayoutConstraint.deactivate(stackConstraints)
        stackView.removeFromSuperview()
        let holder = isDocked ? dockedBackground : floatingContent
        let inset: CGFloat = isDocked ? 10 : 8
        holder.addSubview(stackView)
        stackConstraints = [
            stackView.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            stackView.topAnchor.constraint(equalTo: holder.topAnchor, constant: inset),
            stackView.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -inset),
        ]
        NSLayoutConstraint.activate(stackConstraints)

        guestFloatingLeading?.isActive = false
        guestDockedLeading?.isActive = false
        (isDocked ? guestDockedLeading : guestFloatingLeading)?.isActive = true

        modeButton.image = symbol(mode == .docked ? "rectangle.on.rectangle" : "sidebar.left")
        setToolTip(modeButton, mode == .docked ? "VMToolbar.float" : "VMToolbar.dock")

        if resizingWindow, wasDocked != isDocked {
            resizeWindow(by: isDocked ? VMToolbar.width : -VMToolbar.width)
        }
    }

    // Grows or shrinks the window on its left side, so that the guest display keeps its size and position
    private func resizeWindow(by delta: CGFloat) {
        guard let window = guestView?.window, !window.styleMask.contains(.fullScreen) else { return }
        var frame = window.frame
        frame.origin.x -= delta
        frame.size.width += delta
        window.setFrame(frame, display: true)
    }

    private func isAvailable(_ item: NSMenuItem?) -> Bool {
        var current = item
        while let menuItem = current {
            if !menuItem.isEnabled || menuItem.isHidden {
                return false
            }
            current = menuItem.parent
        }
        return item != nil
    }

    private func perform(_ item: NSMenuItem?) {
        guard let item, let action = item.action, isAvailable(item) else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }

    private func popUp(_ menu: NSMenu?, from button: NSButton) {
        (NSApp.delegate as? AppDelegate)?.refreshVMMenus()
        guard let menu else { return }
        let location = NSPoint(x: button.bounds.maxX + 6, y: button.isFlipped ? 0 : button.bounds.maxY)
        menu.popUp(positioning: nil, at: location, in: button)
    }

    private func makeButton(_ symbolName: String, _ toolTipKey: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: symbol(symbolName) ?? NSImage(), target: self, action: action)
        button.bezelStyle = .recessed
        button.showsBorderOnlyWhileMouseInside = true
        button.imagePosition = .imageOnly
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 32),
            button.heightAnchor.constraint(equalToConstant: 28),
        ])
        setToolTip(button, toolTipKey)
        return button
    }

    private func makeSeparator() -> NSView {
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalToConstant: 24),
            separator.heightAnchor.constraint(equalToConstant: 1),
        ])
        return separator
    }

    private func setToolTip(_ button: NSButton, _ key: String) {
        let text = NSLocalizedString(key, comment: "")
        button.toolTip = text
        button.setAccessibilityLabel(text)
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular))
    }
}

// The guest display hides the host pointer over all its area, the floating toolbar included: show the arrow over the toolbar
private final class ArrowCursorView: NSView {
    private var trackingArea: NSTrackingArea?
    private var isPointerInside = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, isPointerInside {
            isPointerInside = false
            NSCursor.pop()
        }
    }

    override func cursorUpdate(with _: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseEntered(with _: NSEvent) {
        guard !isPointerInside else { return }
        isPointerInside = true
        NSCursor.arrow.push()
    }

    override func mouseMoved(with _: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseExited(with _: NSEvent) {
        guard isPointerInside else { return }
        isPointerInside = false
        NSCursor.pop()
    }
}
