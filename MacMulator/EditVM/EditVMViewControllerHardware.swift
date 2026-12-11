//
//  EditVMViewControllerHardware.swift
//  MacMulator
//
//  Created by Vale on 12/02/21.
//

import Cocoa

class EditVMViewControllerHardware: NSViewController, NSComboBoxDataSource, NSComboBoxDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, VMSettingsLockable {
    @IBOutlet var architectureLabel: NSTextField!
    @IBOutlet var architectureComboBox: NSComboBox!
    @IBOutlet var cpusLabel: NSTextField!
    @IBOutlet var cpusComboBox: NSComboBox!
    @IBOutlet var memoryLabel: NSTextField!
    @IBOutlet var memoryTextView: NSTextField!
    @IBOutlet var memoryStepper: NSStepper!
    @IBOutlet var memorySlider: NSSlider!
    @IBOutlet var minMemoryLabel: NSTextField!
    @IBOutlet var maxMemoryLabel: NSTextField!
    @IBOutlet var drivesTableLabel: NSTextField!
    @IBOutlet var drivesTableView: NSTableView!
    @IBOutlet var openImageButton: NSButton!
    @IBOutlet var createNewDiskButton: NSButton!
    @IBOutlet var importDriveButton: NSButton!
    @IBOutlet var rosettaLabel: NSTextField!
    @IBOutlet var rosettaSwitch: NSSwitch!

    var virtualMachine: VirtualMachine?
    var vmRunner: VirtualMachineRunner?
    var vmLocked = false
    private lazy var cpusRowConstraints: [NSLayoutConstraint] = view.constraints.filter { constraint in
        let verticalAttributes: [NSLayoutConstraint.Attribute] = [.top, .bottom, .centerY, .firstBaseline, .lastBaseline]
        let cpusRowViews: [NSView] = [cpusLabel, cpusComboBox]
        return [(constraint.firstItem, constraint.firstAttribute), (constraint.secondItem, constraint.secondAttribute)].contains { item, attribute in
            cpusRowViews.contains { $0 === item } && verticalAttributes.contains(attribute)
        }
    }

    private lazy var cpusRowAppleVMConstraints = [
        cpusComboBox.centerYAnchor.constraint(equalTo: architectureComboBox.centerYAnchor),
        cpusLabel.centerYAnchor.constraint(equalTo: architectureLabel.centerYAnchor),
        minMemoryLabel.centerYAnchor.constraint(equalTo: maxMemoryLabel.centerYAnchor),
    ]

    var allowedEditsWhileLocked: AllowedEditsWhileLocked {
        if let virtualMachine, isUSBHotPlugAvailable(virtualMachine) {
            return .usbImages
        }
        return .nothing
    }

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
        updateView()
    }

    func setVmRunner(_ vmRunner: VirtualMachineRunner) {
        self.vmRunner = vmRunner
    }

    func setVMLocked(_ locked: Bool) {
        vmLocked = locked
        if isViewLoaded {
            updateView()
        }
    }

    @IBAction func sliderChanged(_ sender: Any) {
        if sender as? NSObject == memorySlider {
            if let virtualMachine {
                memorySlider.intValue = nearestMemoryStep(memorySlider.intValue)
                virtualMachine.memory = memorySlider.intValue
                memoryTextView.stringValue = String(virtualMachine.memory)
                memoryStepper.intValue = virtualMachine.memory
                updateMemoryWarning(virtualMachine)
            }
        }
    }

    @IBAction func stepperChanged(_ sender: Any) {
        if sender as? NSObject == memoryStepper {
            if let virtualMachine {
                virtualMachine.memory = memoryStepper.intValue
                memoryTextView.stringValue = String(virtualMachine.memory)
                memorySlider.intValue = virtualMachine.memory
                updateMemoryWarning(virtualMachine)
            }
        }
    }

    @IBAction func rosettaSwitchChanged(_: Any) {
        guard let virtualMachine else { return }
        virtualMachine.rosettaEnabled = rosettaSwitch.state == .on
        guard VirtualizationFrameworkSupport.isRosettaInstallationNeeded(vm: virtualMachine) else { return }
        VirtualizationFrameworkSupport.installRosetta(window: view.window!, vm: virtualMachine, message: NSLocalizedString("EditVMViewControllerHardware.rosettaInstall", comment: ""), uponCompletion: { installed in
            if !installed {
                virtualMachine.rosettaEnabled = false
                self.rosettaSwitch.state = .off
            }
        })
    }

    @IBAction func openImage(_: Any) {
        Utils.showFileSelector(fileTypes: Utils.IMAGE_TYPES, uponSelection: { panel in
            if let path = panel.url?.path {
                if let virtualMachine = self.virtualMachine {
                    for virtualDrive in virtualMachine.drives {
                        if virtualDrive.path == path {
                            Utils.showAlert(window: self.view.window!, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerHardware.imageAlreadyLoaded", comment: ""), path), virtualMachine: virtualMachine)
                            return
                        }
                    }

                    // no existing drive found
                    var newDrive: VirtualDrive
                    if path.hasSuffix(QemuConstants.FORMAT_QCOW2) || path.hasSuffix(MacMulatorConstants.DISK_EXTENSION) {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_DISK + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_DISK)),
                            format: QemuConstants.FORMAT_UNKNOWN,
                            mediaType: QemuConstants.MEDIATYPE_DISK,
                            size: 0
                        )
                    } else if path.hasSuffix(MacMulatorConstants.EFI_EXTENSION) {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_EFI + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_EFI)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_EFI,
                            size: 0
                        )
                    } else if path.hasSuffix(MacMulatorConstants.IPSW_EXTENSION) {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_IPSW + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_IPSW)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_IPSW,
                            size: 0
                        )
                    } else if virtualMachine.type == MacMulatorConstants.APPLE_VM {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_USB + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_USB)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_USB,
                            size: 0
                        )

                        if #available(macOS 15.0, *), vmRunner?.isVMRunning() == true,
                           let vfRunner = vmRunner as? VirtualizationFrameworkVirtualMachineRunner
                        {
                            vfRunner.attachUSBImageToVM(virtualDrive: newDrive)
                        }
                    } else if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_USB_CDROM + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_USB_CDROM)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_USB_CDROM,
                            size: 0
                        )
                    } else if virtualMachine.architecture == QemuConstants.ARCH_X64, virtualMachine.os == QemuConstants.OS_MAC {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_USB + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_USB)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_USB,
                            size: 0
                        )
                    } else {
                        newDrive = VirtualDrive(
                            path: path,
                            name: QemuConstants.MEDIATYPE_CDROM + "-" + String(Utils.computeNextDriveIndex(virtualMachine, QemuConstants.MEDIATYPE_CDROM)),
                            format: QemuConstants.FORMAT_RAW,
                            mediaType: QemuConstants.MEDIATYPE_CDROM,
                            size: 0
                        )
                    }
                    if vmLocked, newDrive.mediaType != QemuConstants.MEDIATYPE_USB || !isUSBHotPlugAvailable(virtualMachine) {
                        Utils.showAlert(window: self.view.window!, style: NSAlert.Style.informational, message: NSLocalizedString("EditVMViewControllerHardware.imageNeedsStoppedVM", comment: ""), virtualMachine: virtualMachine)
                        return
                    }
                    virtualMachine.addVirtualDrive(newDrive)
                    virtualMachine.writeToPlist()

                    updateView()
                }
            }
        })
    }

    @IBAction func importDrive(_: Any) {
        guard let virtualMachine else { return }
        Utils.showFileSelector(fileTypes: Utils.IMPORT_DRIVE_TYPES, uponSelection: { panel in
            guard let path = panel.url?.path else { return }
            DiskImageManagerFactory().create(forVM: virtualMachine).getDiskImageDetails(path, qemuPath: QemuUtils.getQemuPath(for: virtualMachine), uponCompletion: { details, errorMessage in
                DispatchQueue.main.async {
                    guard let details else {
                        Utils.showAlert(window: self.view.window!, style: .critical, message: String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveUnreadable", comment: ""), (path as NSString).lastPathComponent, errorMessage ?? ""), virtualMachine: virtualMachine)
                        return
                    }
                    let fileName = (path as NSString).lastPathComponent
                    guard Utils.isDiskImageImportSupported(details, virtualMachine) else {
                        self.showImportNotSupported(fileName, details, virtualMachine)
                        return
                    }
                    // A drive saved by MacMulator, in a format this VM uses, is imported as it is
                    if details.metadata != nil, Utils.getDirectlyImportableDiskFormats(virtualMachine).contains(details.format) {
                        self.startDriveImport(path, details, targetFormat: details.format)
                        return
                    }
                    if virtualMachine.type == MacMulatorConstants.APPLE_VM {
                        if details.format == QemuConstants.FORMAT_ASIF {
                            self.startDriveImport(path, details, targetFormat: QemuConstants.FORMAT_ASIF)
                            return
                        }
                        guard Utils.isAsifSupported(virtualMachine) else {
                            self.startDriveImport(path, details, targetFormat: QemuConstants.FORMAT_RAW)
                            return
                        }
                        self.askToConvert(message: String(format: NSLocalizedString("EditVMViewControllerHardware.importAsifImage", comment: ""), fileName),
                                          detail: NSLocalizedString("EditVMViewControllerHardware.importAsifImageDetail", comment: ""),
                                          convertTitle: NSLocalizedString("EditVMViewControllerHardware.importConvertToAsif", comment: ""),
                                          keepTitle: NSLocalizedString("EditVMViewControllerHardware.importUseRaw", comment: ""),
                                          completion: { convert in
                                              self.startDriveImport(path, details, targetFormat: convert ? QemuConstants.FORMAT_ASIF : QemuConstants.FORMAT_RAW)
                                          })
                    } else if details.format == QemuConstants.FORMAT_RAW, !Utils.isQemuImgSupported(virtualMachine) {
                        self.startDriveImport(path, details, targetFormat: QemuConstants.FORMAT_RAW)
                    } else if details.format == QemuConstants.FORMAT_RAW {
                        self.askToConvert(message: String(format: NSLocalizedString("EditVMViewControllerHardware.importRawImage", comment: ""), fileName),
                                          detail: NSLocalizedString("EditVMViewControllerHardware.importRawImageDetail", comment: ""),
                                          convertTitle: NSLocalizedString("EditVMViewControllerHardware.importConvertToQcow2", comment: ""),
                                          keepTitle: NSLocalizedString("EditVMViewControllerHardware.importKeepRaw", comment: ""),
                                          completion: { convert in
                                              self.startDriveImport(path, details, targetFormat: convert ? QemuConstants.FORMAT_QCOW2 : QemuConstants.FORMAT_RAW)
                                          })
                    } else {
                        self.startDriveImport(path, details, targetFormat: QemuConstants.FORMAT_QCOW2)
                    }
                }
            })
        })
    }

    @IBAction func deleteVirtualDrive(_ sender: Any) {
        if let virtualMachine {
            let row = drivesTableView.row(for: sender as! NSView)
            let index = Utils.computeDrivesTableIndex(virtualMachine, row)
            let drive = virtualMachine.drives[index]
            if drive.mediaType == QemuConstants.MEDIATYPE_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_USB || drive.mediaType == QemuConstants.MEDIATYPE_USB_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_IPSW {
                removeVirtualDrive(row, index)
            } else {
                Utils.showPrompt(window: view.window!, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerHardware.confirmDeleteDrive", comment: ""), drive.name), completionHandler: { response in
                    if response.rawValue == Utils.ALERT_RESP_OK {
                        self.removeVirtualDrive(row, index)
                        do {
                            try FileManager.default.removeItem(atPath: drive.path)
                        } catch {
                            print(error.localizedDescription)
                        }
                    }
                }, virtualMachine: virtualMachine)
            }
        }
    }

    override func viewWillAppear() {
        architectureLabel.stringValue = NSLocalizedString("EditVMViewControllerHardware.architectureLabel", comment: "")
        cpusLabel.stringValue = NSLocalizedString("EditVMViewControllerHardware.cpusLabel", comment: "")
        memoryLabel.stringValue = NSLocalizedString("EditVMViewControllerHardware.memoryLabel", comment: "")
        rosettaLabel.stringValue = NSLocalizedString("EditVMViewControllerHardware.rosettaLabel", comment: "")
        drivesTableLabel.stringValue = NSLocalizedString("EditVMViewControllerHardware.drivesTableLabel", comment: "")
        openImageButton.title = NSLocalizedString("EditVMViewControllerHardware.openImageButton", comment: "")
        createNewDiskButton.title = NSLocalizedString("EditVMViewControllerHardware.createNewDiskButton", comment: "")
        importDriveButton.title = NSLocalizedString("EditVMViewControllerHardware.importDriveButton", comment: "")

        for column in drivesTableView.tableColumns {
            if column.identifier.rawValue == "Name" {
                column.headerCell.title = NSLocalizedString("EditVMViewControllerHardware.drivesTableColumnName", comment: "")
            }
            if column.identifier.rawValue == "Type" {
                column.headerCell.title = NSLocalizedString("EditVMViewControllerHardware.drivesTableColumnType", comment: "")
            }
            if column.identifier.rawValue == "Size" {
                column.headerCell.title = NSLocalizedString("EditVMViewControllerHardware.drivesTableColumnSize", comment: "")
            }
            if column.identifier.rawValue == "Path" {
                column.headerCell.title = NSLocalizedString("EditVMViewControllerHardware.drivesTableColumnPath", comment: "")
            }
        }

        updateView()
    }

    override func prepare(for segue: NSStoryboardSegue, sender: Any?) {
        if let virtualMachine {
            if segue.identifier == MacMulatorConstants.NEW_DISK_SEGUE {
                let mediaType = Utils.getMediaTypeForSubType(virtualMachine.os, virtualMachine.subtype)
                let diskName = mediaType + "-" + String(Utils.computeNextDriveIndex(virtualMachine, mediaType))

                var format = QemuConstants.FORMAT_RAW
                if virtualMachine.type == MacMulatorConstants.QEMU_VM {
                    format = QemuConstants.FORMAT_QCOW2
                } else if Utils.isAsifSupported(virtualMachine) {
                    format = QemuConstants.FORMAT_ASIF
                }
                let virtualDrive = VirtualDrive(path: virtualMachine.path, name: diskName, format: format, mediaType: mediaType, size: Int32(Utils.getDefaultDiskSizeForSubType(virtualMachine.os, virtualMachine.subtype)))

                let destinationController = segue.destinationController as! NewDiskViewController
                destinationController.setVirtualDrive(virtualDrive)
                destinationController.setparentController(self)
            }
            if segue.identifier == MacMulatorConstants.EDIT_DISK_SEGUE {
                let destinationController = segue.destinationController as! NewDiskViewController
                let driveTableRow: Int = drivesTableView.row(for: sender as! NSView)
                destinationController.setVirtualDrive(virtualMachine.drives[Utils.computeDrivesTableIndex(virtualMachine, driveTableRow)])
                destinationController.setparentController(self)
                destinationController.setMode(NewDiskViewController.Mode.EDIT)
            }
            if segue.identifier == MacMulatorConstants.SHOW_DRIVE_INFO_SEGUE {
                let destinationController = segue.destinationController as! NSWindowController
                let contentController = destinationController.contentViewController as! DriveInfoViewController
                let driveTableRow: Int = drivesTableView.row(for: sender as! NSView)
                contentController.isVirtualizaionFrameworkInUse = (virtualMachine.type == MacMulatorConstants.APPLE_VM || virtualMachine.type == MacMulatorConstants.APPLE_TEMPLATE_VM)
                contentController.setVirtualDrive(virtualMachine.drives[Utils.computeDrivesTableIndex(virtualMachine, driveTableRow)])
            }
        }
    }

    func numberOfItems(in comboBox: NSComboBox) -> Int {
        if comboBox == architectureComboBox {
            return QemuConstants.ALL_ARCHITECTURES_DESC.count
        } else {
            if let virtualMachine {
                return cpuRange(virtualMachine).count
            }
        }
        return 0
    }

    func comboBox(_ comboBox: NSComboBox, objectValueForItemAt index: Int) -> Any? {
        if comboBox == architectureComboBox {
            return index >= 0 ? QemuConstants.ALL_ARCHITECTURES_DESC[QemuConstants.ALL_ARCHITECTURES[index]] : ""
        }
        if let virtualMachine {
            return cpuRange(virtualMachine).lowerBound + index
        }
        return index + 1
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if (notification.object as! NSComboBox) == architectureComboBox {
            if let virtualMachine, architectureComboBox.indexOfSelectedItem >= 0 {
                virtualMachine.architecture = QemuConstants.ALL_ARCHITECTURES[architectureComboBox.indexOfSelectedItem]

                cpusComboBox.reloadData()
                cpusComboBox.selectItem(at: virtualMachine.cpus - cpuRange(virtualMachine).lowerBound)
                updateMemoryRow(virtualMachine)
            }
        } else if let virtualMachine {
            if cpusComboBox.indexOfSelectedItem >= 0 {
                virtualMachine.cpus = cpuRange(virtualMachine).lowerBound + cpusComboBox.indexOfSelectedItem
            } else {
                virtualMachine.cpus = Utils.getMinCpus(virtualMachine)
            }
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if (notification.object as! NSTextField) == memoryTextView {
            if let virtualMachine {
                let mem = memoryTextView.stringValue
                let mem_num = Utils.toInt32WithAutoLocale(mem)
                if let memory = mem_num {
                    virtualMachine.memory = memory
                    memoryStepper.intValue = virtualMachine.memory
                    memorySlider.intValue = virtualMachine.memory

                    if memory < Utils.getMinMemory(virtualMachine) || memory > Utils.getMaxMemory(virtualMachine) {
                        memoryStepper.isEnabled = false
                        memorySlider.isEnabled = false
                    } else {
                        memoryStepper.isEnabled = true
                        memorySlider.isEnabled = true
                    }
                    updateMemoryWarning(virtualMachine)
                }
            }
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: tableColumn!.identifier, owner: self)
        let index = Utils.computeDrivesTableIndex(virtualMachine, row)

        let drive = virtualMachine?.drives[index]

        if tableColumn?.identifier.rawValue == "Icon" {
            let cellView = cell as! DrivesTableIconCell

            if drive?.mediaType == QemuConstants.MEDIATYPE_DISK {
                cellView.icon.image = NSImage(named: "HD Icon")
            } else if drive?.mediaType == QemuConstants.MEDIATYPE_CDROM {
                cellView.icon.image = NSImage(named: "CD Icon")
            } else if drive?.mediaType == QemuConstants.MEDIATYPE_USB || drive?.mediaType == QemuConstants.MEDIATYPE_IPSW {
                cellView.icon.image = NSImage(named: "USB Icon")
            }
        }

        if tableColumn?.identifier.rawValue == "Name" {
            let cellView = cell as! DrivesTableDriveNameCell
            cellView.label.stringValue = drive?.name ?? ""
            cellView.toolTip = cellView.label.stringValue
        }

        if tableColumn?.identifier.rawValue == "Type" {
            let cellView = cell as! DrivesTableDriveTypeCell
            cellView.label.stringValue = QemuUtils.getDriveTypeDescription(drive?.mediaType ?? "")
            cellView.toolTip = cellView.label.stringValue
        }

        if tableColumn?.identifier.rawValue == "Size" {
            let cellView = cell as! DrivesTableDriveSizeCell
            cellView.label.stringValue = Utils.formatDisk(drive?.size ?? 0)
            cellView.toolTip = cellView.label.stringValue
        }

        if tableColumn?.identifier.rawValue == "Path" {
            let cellView = cell as! DrivesTableDrivePathCell
            cellView.label.stringValue = Utils.unescape(drive?.path ?? "")
            cellView.toolTip = cellView.label.stringValue
        }

        if tableColumn?.identifier.rawValue == "Buttons" {
            let cellView = cell as! DrivesTableButtonsCell
            if let virtualMachine, Utils.isVMTemplate(virtualMachine) {
                cellView.editButton.isEnabled = false
                cellView.deleteButton.isEnabled = false
            } else if let virtualMachine, vmLocked {
                // Only USB images can be detached from a running VM
                cellView.editButton.isEnabled = false
                cellView.deleteButton.isEnabled = drive?.mediaType == QemuConstants.MEDIATYPE_USB && isUSBHotPlugAvailable(virtualMachine)
            } else if drive?.mediaType == QemuConstants.MEDIATYPE_CDROM || drive?.mediaType == QemuConstants.MEDIATYPE_USB || drive?.mediaType == QemuConstants.MEDIATYPE_USB_CDROM || drive?.mediaType == QemuConstants.MEDIATYPE_IPSW {
                cellView.editButton.isEnabled = false
                cellView.deleteButton.isEnabled = true
            } else {
                cellView.editButton.isEnabled = true
                cellView.deleteButton.isEnabled = true
            }
        }

        return cell
    }

    func numberOfRows(in _: NSTableView) -> Int {
        Utils.computeDrivesTableSize(virtualMachine)
    }

    func tableView(_: NSTableView, heightOfRow _: Int) -> CGFloat {
        30.0
    }

    func updateView() {
        if let virtualMachine {
            updateArchitectureRow(virtualMachine)

            architectureComboBox.reloadData()
            architectureComboBox.selectItem(at: QemuConstants.ALL_ARCHITECTURES.firstIndex(of: virtualMachine.architecture) ?? -1)

            cpusComboBox.reloadData()
            cpusComboBox.selectItem(at: virtualMachine.cpus - cpuRange(virtualMachine).lowerBound)

            updateMemoryRow(virtualMachine)
            for control in [architectureComboBox, cpusComboBox, memoryTextView] as [NSControl] {
                control.isEnabled = !vmLocked
            }
            updateRosettaRow(virtualMachine)

            drivesTableView.reloadData()

            updateDriveButtons(virtualMachine)

            let appDelegate = NSApp.delegate as! AppDelegate
            appDelegate.refreshVMMenus()
        }
    }

    func addVirtualDrive(_ virtualDrive: VirtualDrive) {
        virtualMachine?.drives.append(virtualDrive)
        updateView()
    }

    func reloadDrives() {
        drivesTableView.reloadData()
    }

    func driveImported(_ virtualDrive: VirtualDrive) {
        guard let virtualMachine else { return }
        virtualMachine.addVirtualDrive(virtualDrive)
        virtualMachine.writeToPlist()
        updateView()
    }

    func driveImportFailed(error: String) {
        Utils.showAlert(window: view.window!, style: .critical, message: String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveFailed", comment: ""), error), virtualMachine: virtualMachine)
    }

    private func removeVirtualDrive(_ row: Int, _ index: Int) {
        if let virtualMachine {
            drivesTableView.removeRows(at: IndexSet(integer: IndexSet.Element(row)), withAnimation: NSTableView.AnimationOptions.slideUp)
            let removedDrive = virtualMachine.drives.remove(at: index)
            virtualMachine.writeToPlist()
            updateView()

            if #available(macOS 15.0, *), virtualMachine.type == MacMulatorConstants.APPLE_VM, vmRunner?.isVMRunning() == true,
               let vfRunner = vmRunner as? VirtualizationFrameworkVirtualMachineRunner
            {
                vfRunner.detachUSBImageFromVM(virtualDrive: removedDrive)

                let appDelegate = NSApp.delegate as! AppDelegate
                appDelegate.refreshVMMenus()
            }
        }
    }

    /// Enables the drive buttons, each with a tooltip saying what it does or why it is disabled.
    /// The rules are checked in order: the first matching one decides.
    private func updateDriveButtons(_ virtualMachine: VirtualMachine) {
        let isTemplate = Utils.isVMTemplate(virtualMachine)
        let isAppleVM = virtualMachine.type == MacMulatorConstants.APPLE_VM
        // Apple VMs have a single drive
        let hasAppleMainDrive = isAppleVM && Utils.findMainDrive(virtualMachine.drives) != nil

        let openImage: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked, !isUSBHotPlugAvailable(virtualMachine) {
            (false, "drivesVMRunningTooltip")
        } else if vmLocked {
            (true, "openImageVMRunningTooltip")
        } else if isAppleVM, Utils.findIPSWInstallDrive(virtualMachine.drives) != nil {
            (false, "openImageIPSWTooltip")
        } else {
            (true, "openImageTooltip")
        }

        let createNewDisk: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked {
            (false, "drivesVMRunningTooltip")
        } else if hasAppleMainDrive {
            (false, "drivesOneDriveTooltip")
        } else {
            (true, "createNewDiskTooltip")
        }

        let importDrive: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked {
            (false, "drivesVMRunningTooltip")
        } else if isAppleVM, virtualMachine.os != QemuConstants.OS_LINUX {
            // A macOS drive cannot be imported: it needs the files created by the macOS installation
            (false, "importDriveMacOSTooltip")
        } else if hasAppleMainDrive {
            (false, "drivesOneDriveTooltip")
        } else {
            (true, "importDriveTooltip")
        }

        for (button, state) in [(openImageButton!, openImage), (createNewDiskButton!, createNewDisk), (importDriveButton!, importDrive)] {
            button.isEnabled = state.enabled
            button.toolTip = NSLocalizedString("EditVMViewControllerHardware." + state.tooltip, comment: "")
        }
    }

    private func cpuRange(_ virtualMachine: VirtualMachine) -> ClosedRange<Int> {
        let minCpus = min(Utils.getMinCpus(virtualMachine), max(virtualMachine.cpus, 1))
        return minCpus ... max(Utils.getMaxCpus(virtualMachine), virtualMachine.cpus, minCpus)
    }

    private func nearestMemoryStep(_ memory: Int32) -> Int32 {
        let minMemory = Int32(memorySlider.minValue)
        let maxMemory = Int32(memorySlider.maxValue)
        var steps = [minMemory, maxMemory]
        // Powers of two up to 4 GB, then multiples of 2 GB
        var step: Int32 = 16
        while step < maxMemory {
            if step > minMemory {
                steps.append(step)
            }
            step = step < 4096 ? step * 2 : step + 2048
        }
        return steps.min { abs($0 - memory) < abs($1 - memory) } ?? memory
    }

    private func updateMemoryRow(_ virtualMachine: VirtualMachine) {
        let minMemory = Utils.getMinMemory(virtualMachine)
        let maxMemory = Utils.getMaxMemory(virtualMachine)

        minMemoryLabel.stringValue = Utils.formatMemory(Int32(minMemory))
        maxMemoryLabel.stringValue = Utils.formatMemory(Int32(maxMemory))
        memoryStepper.minValue = Double(minMemory)
        memoryStepper.maxValue = Double(maxMemory)
        memorySlider.minValue = Double(minMemory)
        memorySlider.maxValue = Double(maxMemory)

        memoryStepper.intValue = virtualMachine.memory
        memorySlider.intValue = virtualMachine.memory
        memoryTextView.stringValue = String(virtualMachine.memory)

        if virtualMachine.memory < minMemory || virtualMachine.memory > maxMemory {
            memoryStepper.isEnabled = false
            memorySlider.isEnabled = false
        } else {
            memoryStepper.isEnabled = !vmLocked
            memorySlider.isEnabled = !vmLocked
        }
        updateMemoryWarning(virtualMachine)
    }

    private func updateMemoryWarning(_ virtualMachine: VirtualMachine) {
        if Utils.isMemoryAboveSafeLimit(virtualMachine) {
            memoryTextView.textColor = .systemOrange
            memoryTextView.toolTip = String(format: NSLocalizedString("EditVMViewControllerHardware.memoryAboveSafeLimit", comment: ""), Utils.formatMemory(Int32(Utils.getHostMemory())))
        } else {
            memoryTextView.textColor = .controlTextColor
            memoryTextView.toolTip = nil
        }
    }

    private func updateArchitectureRow(_ virtualMachine: VirtualMachine) {
        let isAppleVM = virtualMachine.type == MacMulatorConstants.APPLE_VM || virtualMachine.type == MacMulatorConstants.APPLE_TEMPLATE_VM
        let (originalConstraints, appleVMConstraints) = (cpusRowConstraints, cpusRowAppleVMConstraints)
        architectureLabel.isHidden = isAppleVM
        architectureComboBox.isHidden = isAppleVM
        NSLayoutConstraint.deactivate(isAppleVM ? originalConstraints : appleVMConstraints)
        NSLayoutConstraint.activate(isAppleVM ? appleVMConstraints : originalConstraints)
    }

    private func updateRosettaRow(_ virtualMachine: VirtualMachine) {
        let isSupported = Utils.isRosettaSupported(virtualMachine)
        rosettaLabel.isHidden = !isSupported
        rosettaSwitch.isHidden = !isSupported
        rosettaSwitch.state = virtualMachine.isRosettaEnabled ? .on : .off
        rosettaSwitch.isEnabled = !vmLocked && !Utils.isVMTemplate(virtualMachine)
        rosettaSwitch.toolTip = NSLocalizedString(vmLocked ? "EditVMViewControllerHardware.rosettaVMRunningTooltip" : "EditVMViewControllerHardware.rosettaTooltip", comment: "")
    }

    private func isUSBHotPlugAvailable(_ virtualMachine: VirtualMachine) -> Bool {
        if #available(macOS 15.0, *) {
            return virtualMachine.type == MacMulatorConstants.APPLE_VM && vmRunner?.isVMRunning() == true
        }
        return false
    }

    private func showImportNotSupported(_ fileName: String, _ details: DiskImageDetails, _ virtualMachine: VirtualMachine) {
        let message = if details.format == QemuConstants.FORMAT_ASIF, details.hasBackingFile {
            // An ASIF linked clone is a layer over its template drive, which no tool can merge outside its VM
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveLinkedClone", comment: ""), fileName)
        } else if details.format == QemuConstants.FORMAT_ASIF {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveAsifNotSupported", comment: ""), fileName)
        } else if details.hasBackingFile {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveBackingRequiresQemuImg", comment: ""), fileName)
        } else {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveRequiresQemuImg", comment: ""), fileName, details.format.uppercased(),
                   Utils.getDirectlyImportableDiskFormats(virtualMachine).map { $0.uppercased() }.joined(separator: ", "))
        }
        Utils.showAlert(window: view.window!, style: .warning, message: message, virtualMachine: virtualMachine)
    }

    private func askToConvert(message: String, detail: String, convertTitle: String, keepTitle: String, completion: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        if let virtualMachine {
            alert.icon = NSImage(named: NSImage.Name(Utils.getIconForSubType(virtualMachine.os, virtualMachine.subtype) + ".small"))
        }
        alert.alertStyle = .informational
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: convertTitle)
        alert.addButton(withTitle: keepTitle)
        alert.beginSheetModal(for: view.window!, completionHandler: { response in
            completion(response == .alertFirstButtonReturn)
        })
    }

    private func startDriveImport(_ path: String, _ details: DiskImageDetails, targetFormat: String) {
        guard let virtualMachine,
              let importController = storyboard?.instantiateController(withIdentifier: MacMulatorConstants.IMPORT_DRIVE_CONTROLLER) as? ImportDriveViewController
        else { return }

        // A drive saved by MacMulator keeps its media type
        let savedMediaType = details.metadata?.mediaType
        let mediaType = savedMediaType == QemuConstants.MEDIATYPE_DISK || savedMediaType == QemuConstants.MEDIATYPE_NVME ? savedMediaType! : Utils.getMediaTypeForSubType(virtualMachine.os, virtualMachine.subtype)
        let name = mediaType + "-" + String(Utils.computeNextDriveIndex(virtualMachine, mediaType))
        let gigabyte = 1024.0 * 1024.0 * 1024.0
        let virtualDrive = VirtualDrive(path: virtualMachine.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION, name: name, format: targetFormat, mediaType: mediaType, size: Int32((Double(details.virtualSize) / gigabyte).rounded(.up)))
        virtualDrive.setBlank(blank: false)
        // A VM without a boot drive (e.g. one made to run a cloud image) boots from the imported one
        if !virtualMachine.drives.contains(where: \.isBootDrive) {
            virtualDrive.isBootDrive = true
        }

        importController.setImport(from: path, details: details, into: virtualDrive, of: virtualMachine)
        importController.setParentController(self)
        presentAsSheet(importController)
    }
}
