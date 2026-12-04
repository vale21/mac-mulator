//
//  CreateImageFromFolderViewController.swift
//  MacMulator
//
//  Created by Vale on 02/12/2026.
//

import Cocoa

class FolderImageCreator {
    let folderPath: String
    let imagePath: String

    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    init(folderPath: String, imagePath: String) {
        self.folderPath = folderPath
        self.imagePath = imagePath
    }

    func create(progress: @escaping (Double) -> Void, uponCompletion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let folderSize = FolderImageCreator.size(ofFolder: self.folderPath)
            let errorPipe = Pipe()
            self.process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            // ISO 9660 and Joliet for the older guests, UDF for the files bigger than 4 GB
            self.process.arguments = ["makehybrid", "-iso", "-joliet", "-udf", "-default-volume-name", (self.folderPath as NSString).lastPathComponent, "-o", self.imagePath, self.folderPath]
            self.process.standardOutput = FileHandle.nullDevice
            self.process.standardError = errorPipe
            var launched = false
            do {
                try self.lock.withLock {
                    if !self.cancelled {
                        try self.process.run()
                        launched = true
                    }
                }
            } catch {
                uponCompletion(error.localizedDescription)
                return
            }

            // Read stderr while hdiutil runs: a full pipe would block it
            var errorData = Data()
            let errorRead = DispatchGroup()
            if launched {
                errorRead.enter()
                DispatchQueue.global(qos: .utility).async {
                    errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    errorRead.leave()
                }
            }

            // hdiutil reports no progress: the image grows to about the size of the folder
            while self.process.isRunning {
                let imageSize = (try? FileManager.default.attributesOfItem(atPath: self.imagePath)[.size] as? UInt64) ?? 0
                if folderSize > 0 {
                    progress(min(99, Double(imageSize) * 100 / Double(folderSize)))
                }
                Thread.sleep(forTimeInterval: 0.5)
            }

            errorRead.wait()

            if self.isCancelled {
                try? FileManager.default.removeItem(atPath: self.imagePath)
                uponCompletion(nil)
            } else if self.process.terminationStatus == 0 {
                uponCompletion(nil)
            } else {
                let message = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                try? FileManager.default.removeItem(atPath: self.imagePath)
                uponCompletion(message?.isEmpty == false ? message : String(self.process.terminationStatus))
            }
        }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            if process.isRunning {
                process.terminate()
            }
        }
    }

    static func defaultImagePath(for folderPath: String) -> String {
        let parent = (folderPath as NSString).deletingLastPathComponent
        let name = (folderPath as NSString).lastPathComponent
        var path = parent + "/" + name + ".iso"
        var counter = 2
        while FileManager.default.fileExists(atPath: path) {
            path = parent + "/" + name + " " + String(counter) + ".iso"
            counter += 1
        }
        return path
    }

    private static func size(ofFolder path: String) -> UInt64 {
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var size: UInt64 = 0
        for case let url as URL in enumerator {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true {
                size += UInt64(values.fileSize ?? 0)
            }
        }
        return size
    }
}

class CreateImageFromFolderViewController: NSViewController {
    @IBOutlet var creationProgressLabel: NSTextField!
    @IBOutlet var progressBar: NSProgressIndicator!
    @IBOutlet var estimateTimeRemainingLabel: NSTextField!
    @IBOutlet var cancelButton: NSButton!

    var creator: FolderImageCreator?
    var completion: ((String?) -> Void)?

    func setCreator(_ creator: FolderImageCreator, uponCompletion completion: @escaping (String?) -> Void) {
        self.creator = creator
        self.completion = completion
    }

    @IBAction func cancelButtonPressed(_: Any) {
        cancelButton.isEnabled = false
        creator?.cancel()
    }

    override func viewDidAppear() {
        progressBar.startAnimation(self)
        setEstimateTimeRemainingVisible(false)

        guard let creator else { return }
        creationProgressLabel.stringValue = String(format: NSLocalizedString("CreateImageFromFolderViewController.creatingImage", comment: ""), (creator.imagePath as NSString).lastPathComponent)

        var complete = false
        var error: String? = nil
        creator.create(progress: { percentage in
            DispatchQueue.main.async {
                self.updateProgress(percentage)
            }
        }, uponCompletion: { errorMessage in
            DispatchQueue.main.async {
                error = errorMessage
                complete = true
            }
        })

        let startTime = Int64(Date().timeIntervalSince1970)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true, block: { timer in
            if !complete {
                let progress = self.progressBar.doubleValue
                if !self.progressBar.isIndeterminate, progress > 10 {
                    self.estimateTimeRemainingLabel.stringValue = String(format: NSLocalizedString("CreateVMFileViewController.estimateTimeRemaining", comment: ""), Utils.computeTimeRemaining(startTime: startTime, progress: progress))
                }
            } else {
                timer.invalidate()
                self.progressBar.stopAnimation(self)
                self.dismiss(self)
                if self.creator?.isCancelled != true {
                    self.completion?(error)
                }
            }
        })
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

    private func updateProgress(_ percentage: Double) {
        if progressBar.isIndeterminate {
            progressBar.stopAnimation(self)
            progressBar.isIndeterminate = false
            progressBar.minValue = 0
            progressBar.maxValue = 100

            setEstimateTimeRemainingVisible(true)
            estimateTimeRemainingLabel.stringValue = NSLocalizedString("CreateVMFileViewController.timeRemainingCalculating", comment: "")
        }
        progressBar.doubleValue = percentage
    }
}
