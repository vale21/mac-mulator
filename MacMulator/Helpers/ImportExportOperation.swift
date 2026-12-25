//
//  ImportExportOperation.swift
//  MacMulator
//

import Foundation

/// An import or export in progress, which another thread can cancel
final class ImportExportOperation {
    private let lock = NSLock()
    private var cancelled = false
    private var shell: Shell?

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    func cancel() {
        let runningShell: Shell? = lock.withLock {
            cancelled = true
            return shell
        }
        runningShell?.kill()
    }

    /// The command to stop on cancellation: to be called before it runs, so that a cancelled operation never starts it
    func track(_ shell: Shell) {
        let alreadyCancelled: Bool = lock.withLock {
            self.shell = shell
            return cancelled
        }
        if alreadyCancelled {
            shell.kill()
        }
    }

    func checkCancelled() throws {
        if isCancelled {
            throw CocoaError(.userCancelled)
        }
    }
}
