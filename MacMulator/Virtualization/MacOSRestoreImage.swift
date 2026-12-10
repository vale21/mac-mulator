/*
 See LICENSE folder for this sample’s licensing information.

 Abstract:
 Download the latest macOS restore image from the network.
 */

import Foundation
import Virtualization

@available(macOS 12.0, *)
class MacOSRestoreImage: NSObject {
    private var downloadObserver: NSKeyValueObservation?
    private var vmCreator: VMCreator
    private var vm: VirtualMachine
    private var canceled = false

    init(_ vmCreator: VMCreator, _ vm: VirtualMachine) {
        self.vmCreator = vmCreator
        self.vm = vm
    }

    #if arch(arm64)
        public func download(completionHandler: @escaping (Error?) -> Void) {
            NSLog("Attempting to download latest available restore image.")
            VZMacOSRestoreImage.fetchLatestSupported { [self] (result: Result<VZMacOSRestoreImage, Error>) in
                switch result {
                case let .failure(error):
                    completionHandler(error)

                case let .success(restoreImage):
                    downloadRestoreImage(restoreImage: restoreImage, completionHandler: completionHandler)
                }
            }
        }

        public func cancelDownload() {
            canceled = true
        }
    #endif

    #if arch(arm64)
        private func downloadRestoreImage(restoreImage: VZMacOSRestoreImage, completionHandler: @escaping (Error?) -> Void) {
            let downloadTask = URLSession.shared.downloadTask(with: restoreImage.url) { localURL, _, error in
                if let error {
                    NSLog("Download failed. \(error.localizedDescription).")
                    completionHandler(error)
                    return
                }

                guard let localURL else {
                    completionHandler(URLError(.cannotCreateFile))
                    return
                }

                if !self.canceled {
                    do {
                        try FileManager.default.moveItem(at: localURL, to: URL(fileURLWithPath: self.vm.path + "/" + VirtualizationFrameworkMacOSSupport.RESTORE_IMAGE_NAME))
                    } catch {
                        completionHandler(error)
                        return
                    }

                    completionHandler(nil)
                } else {
                    NSLog("Operation aborted.")
                    guard (try? FileManager.default.removeItem(at: localURL)) != nil else {
                        NSLog("Failed to clean up restore image")
                        return
                    }
                }
            }

            downloadObserver = downloadTask.progress.observe(\.fractionCompleted, options: [.initial, .new]) { _, change in
                NSLog("Restore image download progress: \(change.newValue! * 100).")
                self.vmCreator.setProgress(change.newValue! * 100)
            }
            downloadTask.resume()
        }
    #endif
}
