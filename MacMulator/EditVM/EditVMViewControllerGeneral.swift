//
//  EditVMViewControllerGeneral.swift
//  MacMulator
//
//  Created by Vale on 12/02/21.
//

import Cocoa

class EditVMViewControllerGeneral: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSComboBoxDataSource, NSComboBoxDelegate, NSTextFieldDelegate, NSTextViewDelegate, VMSettingsLockable {
    @IBOutlet var vmTypeLabel: NSTextField!
    @IBOutlet var vmType: NSComboBox!
    @IBOutlet var vmSubTypeLabel: NSTextField!
    @IBOutlet var vmSubType: NSComboBox!
    @IBOutlet var vmNameLabel: NSTextField!
    @IBOutlet var vmName: NSTextField!
    @IBOutlet var vmDescriptionLabel: NSTextField!
    @IBOutlet var vmDescription: NSTextView!
    @IBOutlet var bootOrderLabel: NSTextField!
    @IBOutlet var bootOrderView: NSScrollView!
    @IBOutlet var bootOrderViewLeading: NSLayoutConstraint!
    @IBOutlet var bootOrderTable: NSTableView!
    @IBOutlet var resolutionTable: NSTableView!
    @IBOutlet var resolutionView: NSScrollView!
    @IBOutlet var resolutionViewTop: NSLayoutConstraint!
    @IBOutlet var resolutionViewWidth: NSLayoutConstraint!
    @IBOutlet var resolutionLabelTop: NSTextField!
    @IBOutlet var resolutionlabelSide: NSTextField!

    var virtualMachine: VirtualMachine?
    let accountPasteboardType = NSPasteboard.PasteboardType.string
    var updating = false
    var currentResolution: [Int] = []
    var vmLocked = false
    let allowedEditsWhileLocked = AllowedEditsWhileLocked.nameAndDescription

    var availableResolutions = Utils.getAvailableResolutions()
    let availableResolutionsDesc = Utils.getAvailableResolutionsDesc()

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
        currentResolution = Utils.getResolutionElements(vm.displayResolution)
        updateView()
    }

    /// The first row shows the last resolution of the VM, that the user can not choose when the VM may not have it
    /// QEMU VMs show the boot order list next to the resolution list, with both lists below their titles
    private var qemuResolutionConstraints: [NSLayoutConstraint] {
        [resolutionViewTop, resolutionViewWidth, bootOrderViewLeading]
    }

    private var isLastUsedResolutionSupported: Bool {
        guard let virtualMachine, currentResolution.count == 2 else { return false }
        return Utils.isResolutionAllowed("\(currentResolution[0])x\(currentResolution[1])", by: virtualMachine)
    }

    func setVMLocked(_ locked: Bool) {
        vmLocked = locked
        if isViewLoaded {
            updateView()
        }
    }

    override func viewWillAppear() {
        vmTypeLabel.stringValue = NSLocalizedString("EditVMViewControllerGeneral.vmTypeLabel", comment: "")
        vmSubTypeLabel.stringValue = NSLocalizedString("EditVMViewControllerGeneral.vmSubTypeLabel", comment: "")
        vmNameLabel.stringValue = NSLocalizedString("EditVMViewControllerGeneral.vmNameLabel", comment: "")
        vmDescriptionLabel.stringValue = NSLocalizedString("EditVMViewControllerGeneral.vmDescriptionLabel", comment: "")
        bootOrderLabel.stringValue = NSLocalizedString("EditVMViewControllerGeneral.bootOrderLabel", comment: "")
        resolutionlabelSide.stringValue = NSLocalizedString("EditVMViewControllerGeneral.resolutionlabelSide", comment: "")
        resolutionLabelTop.stringValue = NSLocalizedString("EditVMViewControllerGeneral.resolutionLabelTop", comment: "")

        updateView()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        if let virtualMachine {
            if tableView == bootOrderTable {
                if virtualMachine.architecture == QemuConstants.ARCH_X64 || virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                    return QemuConstants.ALL_BOOT_MODES.count
                } else {
                    return Utils.computeDrivesTableSize(virtualMachine)
                }
            }
            if tableView == resolutionTable {
                return availableResolutions.count + 1
            }
        }
        return 0
    }

    func tableView(_ tableView: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSView()

        if let virtualMachine {
            if tableView == bootOrderTable {
                if virtualMachine.architecture == QemuConstants.ARCH_X64 || virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                    cell.addSubview(NSTextField(labelWithString: QemuConstants.ALL_BOOT_MODES_DESC[QemuConstants.ALL_BOOT_MODES[row]]!))
                } else {
                    cell.addSubview(NSTextField(labelWithString: getDriveDescription(virtualMachine, Utils.computeDrivesTableIndex(virtualMachine, row))))
                }
            }

            if tableView == resolutionTable {
                if row == 0 {
                    let label = NSTextField(labelWithString: Utils.getCustomScreenSizeDesc(width: currentResolution[0], heigh: currentResolution[1]))
                    if !isLastUsedResolutionSupported {
                        label.textColor = .disabledControlTextColor
                    }
                    cell.addSubview(label)
                } else {
                    let resolution = availableResolutions[row - 1]
                    cell.addSubview(NSTextField(labelWithString: availableResolutionsDesc[resolution] ?? Utils.getResolutionOnly(resolution)))
                }
            }
        }

        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        tableView != resolutionTable || row != 0 || isLastUsedResolutionSupported
    }

    func numberOfItems(in comboBox: NSComboBox) -> Int {
        if comboBox == vmType {
            return Utils.getOfferedVMTypes(for: virtualMachine).count
        }
        return vmType == nil ? 1 : Utils.countSubTypes(vmType.stringValue)
    }

    func comboBox(_ comboBox: NSComboBox, objectValueForItemAt index: Int) -> Any? {
        if comboBox == vmType {
            return index < 0 ? nil : Utils.getOfferedVMTypes(for: virtualMachine)[index]
        }
        return vmType == nil ? 1 : Utils.getSubType(vmType.stringValue, index)
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if notification.object as? NSComboBox == vmType {
            vmSubType.stringValue = Utils.getSubType(comboBox(vmType, objectValueForItemAt: vmType.indexOfSelectedItem) as? String, 0)
            vmSubType.reloadData()

            virtualMachine?.os = Utils.getOfferedVMTypes(for: virtualMachine)[vmType.indexOfSelectedItem]
            virtualMachine?.subtype = Utils.getSubType(virtualMachine?.os, 0)

        } else {
            virtualMachine?.subtype = Utils.getSubType(virtualMachine?.os, vmSubType.indexOfSelectedItem)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if (notification.object as! NSTextField) == vmName {
            virtualMachine?.displayName = vmName.stringValue
        }
    }

    func textDidChange(_ notification: Notification) {
        if (notification.object as? NSTextView) == vmDescription {
            virtualMachine?.description = vmDescription.string
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !updating {
            if (notification.object as! NSTableView) == bootOrderTable {
                if let virtualMachine {
                    let row = bootOrderTable.selectedRow
                    if virtualMachine.architecture == QemuConstants.ARCH_X64 || virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                        if row >= 0, row < QemuConstants.ALL_BOOT_MODES.count {
                            virtualMachine.bootMode = QemuConstants.ALL_BOOT_MODES[row]
                        }
                    } else {
                        var i = 0
                        for drive in virtualMachine.drives {
                            if row == i {
                                drive.isBootDrive = true
                            } else {
                                drive.isBootDrive = false
                            }
                            i += 1
                        }
                    }
                }
            }
            if (notification.object as! NSTableView) == resolutionTable {
                if resolutionTable.selectedRow > 0 {
                    virtualMachine?.displayResolution = availableResolutions[resolutionTable.selectedRow - 1]
                    virtualMachine?.displayOrigin = QemuConstants.ORIGIN
                }
            }
        }
    }

    func updateView() {
        if let virtualMachine {
            updating = true
            vmType.stringValue = virtualMachine.os
            vmSubType.stringValue = virtualMachine.subtype

            vmName.stringValue = virtualMachine.displayName
            vmDescription.string = virtualMachine.description

            if virtualMachine.type == MacMulatorConstants.APPLE_VM || virtualMachine.type == MacMulatorConstants.APPLE_TEMPLATE_VM {
                bootOrderLabel.isHidden = true
                bootOrderTable.isHidden = true
                bootOrderView.isHidden = true

                NSLayoutConstraint.deactivate(qemuResolutionConstraints)
                resolutionLabelTop.isHidden = true
                resolutionlabelSide.isHidden = false

            } else {
                bootOrderLabel.isHidden = false
                bootOrderTable.isHidden = false
                bootOrderView.isHidden = false

                NSLayoutConstraint.activate(qemuResolutionConstraints)
                resolutionLabelTop.isHidden = false
                resolutionlabelSide.isHidden = true
            }

            if virtualMachine.architecture == QemuConstants.ARCH_X64 || virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                bootOrderLabel.stringValue = NSLocalizedString("QemuConstants.bootMode", comment: "")
            } else {
                bootOrderLabel.stringValue = NSLocalizedString("QemuConstants.bootDrive", comment: "")
            }

            // Intel macOS guests only get the resolutions that OpenCore can give them
            availableResolutions = Utils.getAvailableResolutions(for: virtualMachine)
            bootOrderTable.reloadData()
            resolutionTable.reloadData()

            selectBootDrive(virtualMachine)
            if isLastUsedResolutionSupported {
                resolutionTable.selectRowIndexes(IndexSet(integer: IndexSet.Element(0)), byExtendingSelection: false)
            } else if let index = availableResolutions.firstIndex(of: virtualMachine.displayResolution) {
                resolutionTable.selectRowIndexes(IndexSet(integer: IndexSet.Element(index + 1)), byExtendingSelection: false)
            } else {
                resolutionTable.deselectAll(nil)
            }

            for control in [vmType, vmSubType, bootOrderTable, resolutionTable] as [NSControl] {
                control.isEnabled = !vmLocked
            }
            updating = false
        }
    }

    private func selectBootDrive(_ virtualMachine: VirtualMachine) {
        if virtualMachine.architecture == QemuConstants.ARCH_X64 || virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
            let defaultBootMode = Utils.getBootModeForSubType(virtualMachine.os, virtualMachine.subtype)
            let index = QemuConstants.ALL_BOOT_MODES.firstIndex(of: virtualMachine.bootMode ?? defaultBootMode) ?? 0
            bootOrderTable.selectRowIndexes(IndexSet(integer: IndexSet.Element(index)), byExtendingSelection: false)
        } else {
            var i = 0
            for drive in virtualMachine.drives {
                if drive.isBootDrive {
                    bootOrderTable.selectRowIndexes(IndexSet(integer: IndexSet.Element(i)), byExtendingSelection: false)
                    return
                }
                i += 1
            }
            bootOrderTable.selectRowIndexes(IndexSet(integer: IndexSet.Element(i)), byExtendingSelection: false)
        }
    }

    private func getDriveDescription(_ vm: VirtualMachine, _ row: Int) -> String {
        if row == vm.drives.count {
            return "Network"
        } else {
            let drive = vm.drives[row]
            let type = QemuUtils.getDriveTypeDescription(drive.mediaType)
            let descr = " (" + type + (drive.size > 0 ? (" " + String(drive.size) + " GB)") : ")")
            return drive.name + descr
        }
    }
}
