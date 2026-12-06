//
//  EditVMViewControllerSharedFolders.swift
//  MacMulator
//
//  Created by Vale on 30/11/2026.
//

import Cocoa

class EditVMViewControllerSharedFolders: NSViewController, NSTableViewDataSource, NSTableViewDelegate, VMSettingsLockable {
    @IBOutlet var sharedFoldersLabel: NSTextField!
    @IBOutlet var backendText: NSTextField!
    @IBOutlet var sharedFoldersTableView: NSTableView!
    @IBOutlet var readOnlyLabel: NSTextField!
    @IBOutlet var readOnlySwitch: NSSwitch!
    @IBOutlet var addSharedFolderButton: NSButton!

    var virtualMachine: VirtualMachine?
    var vmLocked = false

    var allowedEditsWhileLocked: AllowedEditsWhileLocked {
        if let virtualMachine, Utils.isSharedFoldersLiveEditSupported(virtualMachine) {
            return .everything
        }
        return .nothing
    }

    private var editsLocked: Bool {
        vmLocked && allowedEditsWhileLocked != .everything
    }

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
        if isViewLoaded {
            updateView()
        }
    }

    func setVMLocked(_ locked: Bool) {
        vmLocked = locked
        if isViewLoaded {
            updateView()
        }
    }

    @IBAction func addSharedFolder(_: Any) {
        Utils.showDirectorySelector(uponSelection: { panel in
            guard let path = panel.url?.path, let virtualMachine else { return }
            if Utils.isSharedFoldersLimitReached(virtualMachine, window: view.window!) {
                return
            }
            if virtualMachine.containsSharedFolder(path) {
                Utils.showAlert(window: view.window!, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerSharedFolders.folderAlreadyShared", comment: ""), path), virtualMachine: virtualMachine)
                return
            }
            virtualMachine.addSharedFolder(SharedFolder(path: path, readOnly: false))
        })
    }

    @IBAction func deleteSharedFolder(_ sender: Any) {
        guard let virtualMachine, let sharedFolder = sharedFolder(for: sender) else { return }
        virtualMachine.removeSharedFolder(sharedFolder.path)
    }

    @IBAction func showSharedFolderInFinder(_ sender: Any) {
        guard let sharedFolder = sharedFolder(for: sender) else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: sharedFolder.path)
    }

    @IBAction func readOnlyToggleChanged(_ sender: NSButton) {
        if let virtualMachine, let sharedFolder = sharedFolder(for: sender) {
            virtualMachine.setSharedFolder(sharedFolder, readOnly: sender.state == .on)
        }
    }

    @IBAction func readOnlySwitchChanged(_: Any) {
        virtualMachine?.setSharedFoldersReadOnly(readOnlySwitch.state == .on)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(sharedFoldersChanged(_:)), name: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: nil)
    }

    override func viewWillAppear() {
        sharedFoldersLabel.stringValue = NSLocalizedString("EditVMViewControllerSharedFolders.title", comment: "")
        readOnlyLabel.stringValue = NSLocalizedString("EditVMViewControllerSharedFolders.shareReadOnly", comment: "")
        addSharedFolderButton.title = NSLocalizedString("EditVMViewControllerSharedFolders.addSharedFolder", comment: "")
        sharedFoldersTableView.tableColumns[0].headerCell.title = NSLocalizedString("EditVMViewControllerSharedFolders.folder", comment: "")
        sharedFoldersTableView.tableColumns[1].headerCell.title = NSLocalizedString("EditVMViewControllerSharedFolders.path", comment: "")
        sharedFoldersTableView.tableColumns[2].headerCell.title = NSLocalizedString("EditVMViewControllerSharedFolders.readOnly", comment: "")

        updateView()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // The description wraps to the width of the pane, and grows taller when it needs more lines
        if backendText.preferredMaxLayoutWidth != backendText.frame.width {
            backendText.preferredMaxLayoutWidth = backendText.frame.width
        }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        virtualMachine?.sharedFolders?.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, let sharedFolder = virtualMachine?.sharedFolders?[row] else { return nil }
        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: self) as? NSTableCellView

        let overLimitTooltip = isOverLimit(row: row) ? String(format: NSLocalizedString("EditVMViewControllerSharedFolders.folderNotShared", comment: ""), Utils.sharedFoldersLimit(virtualMachine!) ?? 0) : nil
        // Cells are reused: reset the colors of the folders that are shared
        cell?.textField?.textColor = overLimitTooltip != nil ? .systemRed : .labelColor
        switch tableColumn.identifier.rawValue {
        case "Folder":
            cell?.textField?.stringValue = sharedFolder.name
            if overLimitTooltip != nil {
                cell?.imageView?.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: overLimitTooltip)?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed]))
            } else {
                cell?.imageView?.image = NSWorkspace.shared.icon(forFile: sharedFolder.path)
            }
            cell?.toolTip = overLimitTooltip
        case "Path":
            cell?.textField?.stringValue = sharedFolder.path
            cell?.toolTip = overLimitTooltip ?? sharedFolder.path
        case "ReadOnly":
            let checkbox = cell?.subviews.first(where: { $0 is NSButton }) as? NSButton
            checkbox?.state = virtualMachine?.isSharedFolderReadOnly(sharedFolder) == true ? .on : .off
            checkbox?.isEnabled = !editsLocked
        default:
            let deleteButton = cell?.subviews.first(where: { ($0 as? NSButton)?.action == #selector(deleteSharedFolder(_:)) }) as? NSButton
            deleteButton?.isEnabled = !editsLocked
        }
        return cell
    }

    func tableView(_: NSTableView, heightOfRow _: Int) -> CGFloat {
        30.0
    }

    @objc private func sharedFoldersChanged(_ notification: Notification) {
        guard let changedVM = notification.object as? VirtualMachine, changedVM === virtualMachine else { return }
        DispatchQueue.main.async {
            self.updateView()
        }
    }

    private func isOverLimit(row: Int) -> Bool {
        guard let virtualMachine, let limit = Utils.sharedFoldersLimit(virtualMachine) else { return false }
        return row >= limit
    }

    private func sharedFolder(for sender: Any) -> SharedFolder? {
        guard let view = sender as? NSView else { return nil }
        let row = sharedFoldersTableView.row(for: view)
        guard row >= 0, let sharedFolders = virtualMachine?.sharedFolders, row < sharedFolders.count else { return nil }
        return sharedFolders[row]
    }

    private func updateView() {
        let backend = virtualMachine.map { Utils.sharedFoldersBackend($0) } ?? .none
        let singleReadOnlySwitch = backend == .spice

        backendText.stringValue = backendDescription(backend)

        let pathColumn = sharedFoldersTableView.tableColumns[1]
        let readOnlyColumn = sharedFoldersTableView.tableColumns[2]
        if readOnlyColumn.isHidden != singleReadOnlySwitch {
            readOnlyColumn.isHidden = singleReadOnlySwitch
            let freedWidth = readOnlyColumn.width + sharedFoldersTableView.intercellSpacing.width
            pathColumn.width += singleReadOnlySwitch ? freedWidth : -freedWidth
        }
        readOnlyLabel.isHidden = !singleReadOnlySwitch
        readOnlySwitch.isHidden = !singleReadOnlySwitch
        readOnlySwitch.state = virtualMachine?.isSharedFoldersShareReadOnly == true ? .on : .off
        readOnlySwitch.isEnabled = !editsLocked

        addSharedFolderButton.isEnabled = !editsLocked
        sharedFoldersTableView.reloadData()
    }

    private func backendDescription(_ backend: SharedFoldersBackend) -> String {
        switch backend {
        case .spice:
            NSLocalizedString("EditVMViewControllerSharedFolders.backendSpice", comment: "")
        case .virtFS:
            virtFSDescription()
        case .virtioFS:
            virtioFSDescription()
        case .none:
            noSharingDescription()
        }
    }

    private func virtFSDescription() -> String {
        let description = NSLocalizedString("EditVMViewControllerSharedFolders.backendVirtFS", comment: "")
        guard let virtualMachine, let limit = Utils.sharedFoldersLimit(virtualMachine), (virtualMachine.sharedFolders?.count ?? 0) > limit else { return description }
        return description + "\n" + String(format: NSLocalizedString("EditVMViewControllerSharedFolders.overLimit", comment: ""), limit)
    }

    private func virtioFSDescription() -> String {
        guard let virtualMachine, virtualMachine.os != QemuConstants.OS_MAC else { return NSLocalizedString("EditVMViewControllerSharedFolders.backendVirtioFSMac", comment: "") }
        let key = Utils.isMacMulatorToolsSupported(virtualMachine) ? "EditVMViewControllerSharedFolders.backendVirtioFSLinux" : "EditVMViewControllerSharedFolders.backendVirtioFSLinuxNoTools"
        return NSLocalizedString(key, comment: "")
    }

    private func noSharingDescription() -> String {
        guard let virtualMachine else { return NSLocalizedString("EditVMViewControllerSharedFolders.backendNone", comment: "") }
        if virtualMachine.type == MacMulatorConstants.APPLE_VM {
            return NSLocalizedString("EditVMViewControllerSharedFolders.backendNoneAppleMac", comment: "")
        }
        let reason = switch virtualMachine.os {
        case QemuConstants.OS_MAC:
            "EditVMViewControllerSharedFolders.backendNoneMac"
        case QemuConstants.OS_WIN:
            "EditVMViewControllerSharedFolders.backendNoneWindows"
        default:
            "EditVMViewControllerSharedFolders.backendNone"
        }
        var lines = [NSLocalizedString(reason, comment: "")]
        if let hostAddress = Utils.hostAddressForGuest(virtualMachine) {
            lines.append(String(format: NSLocalizedString("EditVMViewControllerSharedFolders.alternativeNetwork", comment: ""), hostAddress))
        }
        if Utils.isUSBImageAttachSupported(virtualMachine) {
            lines.append(NSLocalizedString("EditVMViewControllerSharedFolders.alternativeImage", comment: ""))
        }
        return lines.joined(separator: "\n")
    }
}
