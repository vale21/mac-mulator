import Cocoa

class ConvertVMViewController: NSViewController {
    @IBOutlet var convertingVMLabel: NSTextField!
    @IBOutlet var progressBar: NSProgressIndicator!
    @IBOutlet var estimateTimeRemainingLabel: NSTextField!

    var operation: VMConversionOperation?
    var parentController: VirtualMachineViewController?
    var virtualMachine: VirtualMachine?
    var message: String?

    func setOperation(_ operation: VMConversionOperation) {
        self.operation = operation
    }

    func setParentController(_ parentController: VirtualMachineViewController) {
        self.parentController = parentController
    }

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
    }

    func setMessage(_ message: String) {
        self.message = message
    }

    override func viewDidAppear() {
        convertingVMLabel.stringValue = message ?? NSLocalizedString("ConvertVMViewController.convertingVM", comment: "")
        progressBar.startAnimation(self)
        setEstimateTimeRemainingVisible(false)

        guard let virtualMachine, let operation else {
            let startTime = Int64(Date().timeIntervalSince1970)
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true, block: { timer in
                guard self.view.window != nil else {
                    timer.invalidate()
                    return
                }
                self.updateEstimateTimeRemaining(startTime: startTime)
            })
            return
        }

        if #available(macOS 13.0, *) {
            var complete = false
            var error: String? = nil

            let converter = VMConversionHelper()
            converter.progress = { percentage in self.updateProgress(percentage) }
            converter.convert(virtualMachine, operation: operation) { message in
                error = message
                complete = true
            }

            let startTime = Int64(Date().timeIntervalSince1970)
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true, block: { timer in

                if !complete {
                    self.updateEstimateTimeRemaining(startTime: startTime)
                } else {
                    timer.invalidate()
                    self.progressBar.stopAnimation(self)
                    self.dismiss(self)

                    if operation == .convertToFullClone {
                        self.parentController?.vmConvertedToFullClone(virtualMachine, error)
                    } else if error == nil {
                        self.parentController?.vmConverted(virtualMachine)
                    } else {
                        self.parentController?.vmFailedConversion(virtualMachine, error ?? "")
                    }
                    return
                }
            })
        }
    }

    func updateProgress(_ percentage: Double) {
        DispatchQueue.main.async {
            let bar = self.progressBar!
            if bar.isIndeterminate {
                bar.stopAnimation(self)
                bar.isIndeterminate = false
                bar.minValue = 0
                bar.maxValue = 100

                self.setEstimateTimeRemainingVisible(true)
                self.estimateTimeRemainingLabel.stringValue = NSLocalizedString("CreateVMFileViewController.timeRemainingCalculating", comment: "")
            }
            bar.doubleValue = percentage
        }
    }

    private func updateEstimateTimeRemaining(startTime: Int64) {
        let progress = progressBar.doubleValue
        if !progressBar.isIndeterminate, progress > 10 {
            estimateTimeRemainingLabel.stringValue = String(format: NSLocalizedString("CreateVMFileViewController.estimateTimeRemaining", comment: ""), Utils.computeTimeRemaining(startTime: startTime, progress: progress))
        }
    }

    private func setEstimateTimeRemainingVisible(_ visible: Bool) {
        estimateTimeRemainingLabel.isHidden = !visible
        let size = NSSize(width: view.frame.width, height: visible ? 107 : 82)
        if let window = view.window {
            // Subviews are pinned to the top, so keep the top edge fixed while resizing.
            var frame = window.frame
            let newHeight = window.frameRect(forContentRect: NSRect(origin: .zero, size: size)).height
            frame.origin.y += frame.height - newHeight
            frame.size.height = newHeight
            window.setFrame(frame, display: true, animate: true)
        } else {
            preferredContentSize = size
        }
    }
}
