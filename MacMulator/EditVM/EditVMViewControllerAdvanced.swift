//
//  EditVMViewControllerAdvanced.swift
//  MacMulator
//
//  Created by Vale on 12/02/21.
//

import Cocoa

class EditVMViewControllerAdvanced: NSViewController, NSTextFieldDelegate, NSTextViewDelegate, VMSettingsLockable {
    @IBOutlet var useBundledQemuSwitch: NSSwitch!
    @IBOutlet var useBundledQemuLabel: NSTextField!
    @IBOutlet var qemuPathLabel: NSTextField!
    @IBOutlet var qemuPathView: NSTextField!
    @IBOutlet var accelerateVM: NSButton!
    @IBOutlet var qemuPathButton: NSButton!
    @IBOutlet var qemuCommandLabel: NSTextField!
    @IBOutlet var qemuCommandDescription: NSTextField!
    @IBOutlet var fullCommandView: NSTextView!

    var virtualMachine: VirtualMachine?
    var vmLocked = false

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
        updateView()
    }

    func setVMLocked(_ locked: Bool) {
        vmLocked = locked
        if isViewLoaded {
            updateView()
        }
    }

    @IBAction func findButtonClicked(_: Any) {
        Utils.showDirectorySelector(uponSelection: {
            panel in
            if let path = panel.url?.path {
                qemuPathView.stringValue = path
                virtualMachine?.qemuPath = path
                updateView()
            }
        })
    }

    @IBAction func useBundledQemuChanged(_: Any) {
        guard let virtualMachine else { return }
        let globalBundled = WorkspaceState.shared.useBundledQemu
        // The VM's own Qemu path is kept: turning the switch off again brings it back
        if useBundledQemuSwitch.state == .on {
            virtualMachine.useBundledQemu = globalBundled && virtualMachine.qemuPath == nil ? nil : true
        } else {
            virtualMachine.useBundledQemu = globalBundled ? false : nil
        }
        updateView()
    }

    @IBAction func accelerateToggleChanged(_: Any) {
        if let virtualMachine {
            virtualMachine.hvf = accelerateVM.state == NSButton.StateValue.on
            updateQemuCommand(virtualMachine)
        }
    }

    override func viewWillAppear() {
        useBundledQemuLabel.stringValue = NSLocalizedString("EditVMViewControllerAdvanced.useBundledQemu", comment: "")
        useBundledQemuSwitch.toolTip = NSLocalizedString("EditVMViewControllerAdvanced.useBundledQemuTooltip", comment: "")
        qemuPathLabel.stringValue = NSLocalizedString("EditVMViewControllerAdvanced.qemuPathLabel", comment: "")
        accelerateVM.title = NSLocalizedString("EditVMViewControllerAdvanced.accelerateVM", comment: "")
        qemuPathButton.title = NSLocalizedString("EditVMViewControllerAdvanced.qemuPathButton", comment: "")
        qemuCommandLabel.stringValue = NSLocalizedString("EditVMViewControllerAdvanced.qemuCommandLabel", comment: "")
        qemuCommandDescription.stringValue = NSLocalizedString("EditVMViewControllerAdvanced.qemuCommandDescription", comment: "")

        updateView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        #if APPSTORE
            // The App Store flavor always runs the bundled Qemu: a per-VM Qemu path makes no sense.
            useBundledQemuSwitch.isHidden = true
            useBundledQemuLabel.isHidden = true
            qemuPathLabel.isHidden = true
            qemuPathView.isHidden = true
            qemuPathButton.isHidden = true
            collapseQemuPathSpace()
        #endif
    }

    func controlTextDidChange(_ notification: Notification) {
        if (notification.object as! NSTextField) == qemuPathView {
            if let virtualMachine {
                let originalPath = WorkspaceState.shared.qemuPath

                if qemuPathView.stringValue != originalPath {
                    if qemuPathView.stringValue != "" {
                        virtualMachine.qemuPath = qemuPathView.stringValue
                    } else {
                        virtualMachine.qemuPath = nil
                    }
                } else {
                    virtualMachine.qemuPath = nil
                }
            }
        }

        updateView()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if (notification.object as! NSTextField) == qemuPathView, let virtualMachine, virtualMachine.qemuPath != nil {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: qemuPathView.stringValue) {
                _ = QemuCapabilitiesReporter.getInstance(forQemuPath: qemuPathView.stringValue)
            } else {
                Utils.showAlert(window: view.window!, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("PreferencesViewController.pathDoesNotExists", comment: ""), qemuPathView.stringValue), virtualMachine: nil)
            }
        }
    }

    func textDidChange(_ notification: Notification) {
        if (notification.object as? NSTextView) == fullCommandView {
            if let virtualMachine {
                let runner = QemuRunner(virtualMachine: virtualMachine)
                let originalCommand = runner.getQemuCommand()

                if fullCommandView.string != originalCommand {
                    if fullCommandView.string != "" {
                        virtualMachine.qemuCommand = fullCommandView.string
                    } else {
                        virtualMachine.qemuCommand = nil
                    }
                } else {
                    virtualMachine.qemuCommand = nil
                }
                QemuUtils.trustQemuCommand(of: virtualMachine)
            }
        }
    }

    #if APPSTORE
        /// Hidden views still take part in Auto Layout, so the controls anchored below the Qemu path field
        /// are re-anchored to fill the space left by the hidden Qemu path controls.
        private func collapseQemuPathSpace() {
            let anchoredToPathField = view.constraints.filter {
                ($0.firstItem === accelerateVM || $0.firstItem === qemuCommandLabel) &&
                    $0.firstAttribute == .top &&
                    $0.secondItem === qemuPathView
            }
            NSLayoutConstraint.deactivate(anchoredToPathField)

            NSLayoutConstraint.activate([
                accelerateVM.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
                qemuCommandLabel.topAnchor.constraint(equalTo: accelerateVM.bottomAnchor, constant: 24),
            ])
        }
    #endif

    private func updateQemuCommand(_ virtualMachine: VirtualMachine) {
        let runner = QemuRunner(virtualMachine: virtualMachine)
        fullCommandView.string = runner.getQemuCommand()
        // The bundled Qemu path is not editable: the field keeps the custom path, used once the switch is off
        qemuPathView.stringValue = virtualMachine.qemuPath ?? WorkspaceState.shared.qemuPath
    }

    private func updateQemuPathControls(_ virtualMachine: VirtualMachine) {
        let customQemu = !QemuUtils.usesBundledQemu(virtualMachine)
        useBundledQemuSwitch.state = customQemu ? .off : .on
        useBundledQemuSwitch.isEnabled = !vmLocked
        qemuPathLabel.textColor = customQemu ? .labelColor : .disabledControlTextColor
        qemuPathView.isEnabled = customQemu && !vmLocked
        qemuPathButton.isEnabled = customQemu && !vmLocked

        let toolTip = NSLocalizedString(customQemu ? "EditVMViewControllerAdvanced.qemuPathTooltip" : "EditVMViewControllerAdvanced.qemuPathDisabledTooltip", comment: "")
        qemuPathLabel.toolTip = toolTip
        qemuPathView.toolTip = toolTip
        qemuPathButton.toolTip = toolTip
    }

    private func updateView() {
        if let virtualMachine {
            updateQemuCommand(virtualMachine)

            let vmArchitecture = Utils.getMachineArchitecture(virtualMachine.architecture)

            if Utils.hostArchitecture() != vmArchitecture || Utils.isRunningInEmulation() {
                accelerateVM.state = NSButton.StateValue.off
                accelerateVM.isEnabled = false
                if Utils.isRunningInEmulation() {
                    accelerateVM.toolTip = NSLocalizedString("EditVMViewControllerAdvanced.rosettaNotAvailable", comment: "")
                } else {
                    accelerateVM.toolTip = String(format: NSLocalizedString("EditVMViewControllerAdvanced.featureNotAvailable", comment: ""), vmArchitecture, Utils.hostArchitecture() ?? "")
                }
            } else {
                accelerateVM.isEnabled = true
                if let hvf = virtualMachine.hvf {
                    accelerateVM.state = hvf ? NSButton.StateValue.on : NSButton.StateValue.off
                } else {
                    accelerateVM.state = Utils.getAccelForSubType(virtualMachine.os, virtualMachine.subtype) ? NSButton.StateValue.on : NSButton.StateValue.off
                }
            }

            accelerateVM.isEnabled = accelerateVM.isEnabled && !vmLocked
            updateQemuPathControls(virtualMachine)
            fullCommandView.isEditable = !vmLocked
            fullCommandView.textColor = vmLocked ? .disabledControlTextColor : .textColor
        }
    }
}
