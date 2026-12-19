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
        let qemuRunner = vmLocked ? vmRunner as? QemuRunner : nil
        Utils.showFileSelector(contentTypes: qemuRunner != nil ? Utils.IMAGE_TYPES_USB : Utils.IMAGE_TYPES, uponSelection: { panel in
            if let path = panel.url?.path {
                if let virtualMachine = self.virtualMachine {
                    guard let newDrive = DriveEditHelper.drive(forImageAt: path, in: virtualMachine) else {
                        Utils.showAlert(window: self.view.window!, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerHardware.imageAlreadyLoaded", comment: ""), path), virtualMachine: virtualMachine)
                        return
                    }
                    if let qemuRunner, let usbDrive = DriveEditHelper.usbDrive(forImageAt: path, in: virtualMachine) {
                        attachImageLive(usbDrive, to: virtualMachine, with: qemuRunner)
                        return
                    }
                    if newDrive.mediaType == QemuConstants.MEDIATYPE_USB, virtualMachine.type == MacMulatorConstants.APPLE_VM, #available(macOS 15.0, *), vmRunner?.isVMRunning() == true,
                       let vfRunner = vmRunner as? VirtualizationFrameworkVirtualMachineRunner
                    {
                        vfRunner.attachUSBImageToVM(virtualDrive: newDrive)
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
        Utils.showFileSelector(contentTypes: Utils.IMPORT_DRIVE_TYPES, uponSelection: { panel in
            guard let path = panel.url?.path else { return }
            DiskImageManagerFactory().create(forVM: virtualMachine).getDiskImageDetails(path, qemuPath: QemuUtils.getQemuPath(for: virtualMachine), uponCompletion: { details, errorMessage in
                DispatchQueue.main.async {
                    guard let details else {
                        Utils.showAlert(window: self.view.window!, style: .critical, message: String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveUnreadable", comment: ""), (path as NSString).lastPathComponent, errorMessage ?? ""), virtualMachine: virtualMachine)
                        return
                    }
                    let fileName = (path as NSString).lastPathComponent
                    switch DriveEditHelper.importPlan(for: details, into: virtualMachine) {
                    case .unsupported:
                        Utils.showAlert(window: self.view.window!, style: .warning, message: DriveEditHelper.importNotSupportedMessage(fileName, details, virtualMachine), virtualMachine: virtualMachine)
                    case let .importAs(format):
                        self.startDriveImport(path, details, targetFormat: format)
                    case .askToConvertToAsif:
                        self.askToConvert(message: String(format: NSLocalizedString("EditVMViewControllerHardware.importAsifImage", comment: ""), fileName),
                                          detail: NSLocalizedString("EditVMViewControllerHardware.importAsifImageDetail", comment: ""),
                                          convertTitle: NSLocalizedString("EditVMViewControllerHardware.importConvertToAsif", comment: ""),
                                          keepTitle: NSLocalizedString("EditVMViewControllerHardware.importUseRaw", comment: ""),
                                          completion: { convert in
                                              self.startDriveImport(path, details, targetFormat: convert ? QemuConstants.FORMAT_ASIF : QemuConstants.FORMAT_RAW)
                                          })
                    case .askToConvertToQcow2:
                        self.askToConvert(message: String(format: NSLocalizedString("EditVMViewControllerHardware.importRawImage", comment: ""), fileName),
                                          detail: NSLocalizedString("EditVMViewControllerHardware.importRawImageDetail", comment: ""),
                                          convertTitle: NSLocalizedString("EditVMViewControllerHardware.importConvertToQcow2", comment: ""),
                                          keepTitle: NSLocalizedString("EditVMViewControllerHardware.importKeepRaw", comment: ""),
                                          completion: { convert in
                                              self.startDriveImport(path, details, targetFormat: convert ? QemuConstants.FORMAT_QCOW2 : QemuConstants.FORMAT_RAW)
                                          })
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
            if !DriveEditHelper.deletesImageFile(drive) {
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
                cellView.deleteButton.isEnabled = [QemuConstants.MEDIATYPE_USB, QemuConstants.MEDIATYPE_USB_CDROM].contains(drive?.mediaType ?? "") && isUSBHotPlugAvailable(virtualMachine)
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
            } else if let qemuRunner = vmRunner as? QemuRunner, qemuRunner.isVMRunning() {
                qemuRunner.detachUSBImageFromVM(virtualDrive: removedDrive) { error in
                    if let error {
                        Utils.showAlert(window: self.view.window, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.couldNotDetachImage", comment: ""), removedDrive.path, error.localizedDescription), virtualMachine: virtualMachine)
                    }
                }
                (NSApp.delegate as? AppDelegate)?.refreshVMMenus()
            }
        }
    }

    private func updateDriveButtons(_ virtualMachine: VirtualMachine) {
        let states = DriveEditHelper.driveButtonStates(virtualMachine, vmLocked: vmLocked, usbHotPlugAvailable: isUSBHotPlugAvailable(virtualMachine))
        for (button, state) in [(openImageButton!, states.openImage), (createNewDiskButton!, states.createNewDisk), (importDriveButton!, states.importDrive)] {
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
        if Utils.isQemuVirtualMachine(virtualMachine) {
            return Utils.isUSBImageAttachSupported(virtualMachine) && (vmRunner as? QemuRunner)?.isVMRunning() == true
        }
        if #available(macOS 15.0, *) {
            return virtualMachine.type == MacMulatorConstants.APPLE_VM && vmRunner?.isVMRunning() == true
        }
        return false
    }

    private func attachImageLive(_ drive: VirtualDrive, to virtualMachine: VirtualMachine, with runner: QemuRunner) {
        virtualMachine.addVirtualDrive(drive)
        virtualMachine.writeToPlist()
        updateView()
        (NSApp.delegate as? AppDelegate)?.refreshVMMenus()

        runner.attachUSBImageToVM(virtualDrive: drive) { error in
            guard let error else { return }
            // An image that could not be attached would otherwise show up at the next boot
            virtualMachine.removeVirtualDrive(drive.path)
            virtualMachine.writeToPlist()
            self.updateView()
            (NSApp.delegate as? AppDelegate)?.refreshVMMenus()
            Utils.showAlert(window: self.view.window, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualMachineViewController.couldNotAttachImage", comment: ""), drive.path, error.localizedDescription), virtualMachine: virtualMachine)
        }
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

        let virtualDrive = DriveEditHelper.importedDrive(details, targetFormat: targetFormat, into: virtualMachine)

        importController.setImport(from: path, details: details, into: virtualDrive, of: virtualMachine)
        importController.setParentController(self)
        presentAsSheet(importController)
    }
}
