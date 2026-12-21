//
//  Shell.swift
//  MacMulator
//
//  Created by Vale on 03/02/21.
//

import Foundation

class Shell {
    let task = Process()

    /// Optional handler invoked with each new chunk of output (stdout or stderr) as soon as it is read.
    var outputHandler: ((String) -> Void)?

    var pidFilePath: String?

    var willWritePidFile: (() -> Void)?

    var isKillRequested: Bool {
        launchLock.withLock { killRequested }
    }

    private let launchLock = NSLock()
    private var killRequested = false
    private var launched = false
    private let completion = DispatchGroup()
    private let pipe_out = Pipe()
    private let pipe_err = Pipe()
    private let outputLock = NSLock()
    private let stdout = CapturedOutput()
    private let stderr = CapturedOutput()
    private var output = ""
    private let streamsOpen = DispatchGroup()
    private var finished = false
    private var watchdog: Process?
    private let watchdogPipe = Pipe()
    private let watchdogExited = DispatchSemaphore(value: 0)

    func runCommand(_ command: String, _ currentDirectoryPath: String, uponCompletion completionHandler: @escaping (Int32, String?) -> Void) {
        completion.enter()
        let callback = { (code: Int32, message: String?) in
            self.completion.leave()
            completionHandler(code, message)
        }
        DispatchQueue.global().async {
            print("Running " + command + " in " + currentDirectoryPath)
            // No shell is involved: the command is split here and executed directly, so nothing in it is expanded or run as code
            guard let arguments = Shell.splitArguments(command), let executable = arguments.first else {
                callback(-1, String(format: NSLocalizedString("Shell.unsupportedCommand", comment: ""), command))
                return
            }
            var cancelled = false
            var alreadyLaunched = false
            do {
                // Checked together with the launch: a kill that comes first must keep the command from starting at all
                try self.launchLock.withLock {
                    guard !self.killRequested else {
                        cancelled = true
                        return
                    }
                    // A Process can be launched once: launching it again raises an exception instead of throwing
                    guard !self.launched else {
                        alreadyLaunched = true
                        return
                    }
                    self.launched = true
                    self.task.currentDirectoryPath = currentDirectoryPath
                    self.task.standardOutput = self.pipe_out
                    self.task.standardError = self.pipe_err
                    self.capture(self.pipe_out, into: self.stdout)
                    self.capture(self.pipe_err, into: self.stderr)

                    self.task.executableURL = Shell.resolveExecutable(executable, currentDirectoryPath)
                    self.task.arguments = Array(arguments.dropFirst())

                    self.task.terminationHandler = { task in
                        task.terminationHandler = nil
                        // The last output may still be in the pipes; a child left running could keep them open, so this is bounded.
                        // Not waited for here: blocking on the lower QoS pipe readers would be a priority inversion
                        self.streamsOpen.notify(queue: .global()) { self.finishCommand(callback) }
                        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { self.finishCommand(callback) }
                    }
                    try self.task.run()
                    if let pidFilePath = self.pidFilePath, let info = Shell.processInfo(self.task.processIdentifier) {
                        self.willWritePidFile?()
                        try? Shell.pidFileContents(self.task.processIdentifier, info.startTime).write(toFile: pidFilePath, atomically: true, encoding: .utf8)
                        self.startWatchdog(for: self.task.processIdentifier)
                    }
                }
                if cancelled {
                    callback(0, nil)
                } else if alreadyLaunched {
                    callback(-1, String(format: NSLocalizedString("Shell.alreadyLaunched", comment: ""), command))
                }
            } catch {
                print(error.localizedDescription)
                self.task.terminationHandler = nil
                self.pipe_err.fileHandleForReading.readabilityHandler = nil
                self.pipe_out.fileHandleForReading.readabilityHandler = nil
                self.outputLock.withLock {
                    self.stderr.text.append(error.localizedDescription)
                }
                callback(-1, error.localizedDescription)
            }
        }
    }

    func isRunning() -> Bool {
        task.isRunning
    }

    func kill(escalatingAfter timeout: TimeInterval = 5) {
        let processIdentifier: pid_t? = launchLock.withLock {
            killRequested = true
            return task.isRunning ? task.processIdentifier : nil
        }
        guard let processIdentifier else { return }
        task.terminate()
        // A process stuck (e.g. on I/O) may never handle SIGTERM: it would keep running, holding its locks
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) {
            if self.task.isRunning {
                Darwin.kill(processIdentifier, SIGKILL)
            }
        }
    }

    func waitForCommand() {
        task.waitUntilExit()
    }

    func waitUntilFinished() {
        completion.wait()
    }

    func readFromStandardOutput() -> String {
        outputLock.withLock { stdout.text }
    }

    func readFromStandardError() -> String {
        outputLock.withLock { stderr.text }
    }

    func readFromConsole() -> String {
        outputLock.withLock { output }
    }

    static func splitArguments(_ command: String) -> [String]? {
        let unsupportedCharacters: Set<Character> = [";", "&", "|", "<", ">", "(", ")", "$", "`"]
        let characters = Array(command)
        var arguments: [String] = []
        var current = ""
        var inArgument = false
        var index = 0

        while index < characters.count {
            let character = characters[index]
            index += 1
            switch character {
            case "\\":
                guard index < characters.count else { return nil }
                if characters[index] != "\n" {
                    current.append(characters[index])
                    inArgument = true
                }
                index += 1
            case "'":
                guard let end = characters[index...].firstIndex(of: "'") else { return nil }
                current.append(contentsOf: characters[index ..< end])
                index = end + 1
                inArgument = true
            case "\"":
                inArgument = true
                var closed = false
                while index < characters.count, !closed {
                    let quoted = characters[index]
                    index += 1
                    if quoted == "\"" {
                        closed = true
                    } else if quoted == "$" || quoted == "`" {
                        return nil
                    } else if quoted == "\\", index < characters.count, "\"\\$`\n".contains(characters[index]) {
                        if characters[index] != "\n" {
                            current.append(characters[index])
                        }
                        index += 1
                    } else {
                        current.append(quoted)
                    }
                }
                guard closed else { return nil }
            case _ where character.isWhitespace:
                if inArgument {
                    arguments.append(current)
                    current = ""
                    inArgument = false
                }
            case _ where unsupportedCharacters.contains(character):
                return nil
            default:
                current.append(character)
                inArgument = true
            }
        }
        if inArgument {
            arguments.append(current)
        }
        return arguments
    }

    static func terminateOrphanedProcess(pidFilePath: String, namePrefix: String, timeout: TimeInterval = 5) {
        guard let contents = try? String(contentsOfFile: pidFilePath, encoding: .utf8) else { return }
        // The start time tells the recorded process apart from a later one that reused its pid
        if let processIdentifier = pid_t(contents.split(separator: " ").first ?? ""), processIdentifier > 1,
           let info = processInfo(processIdentifier), info.name.hasPrefix(namePrefix),
           contents.trimmingCharacters(in: .whitespacesAndNewlines) == pidFileContents(processIdentifier, info.startTime)
        {
            // Only a process adopted by launchd was left behind: otherwise this MacMulator is still running it
            guard info.parent == 1 else { return }

            print("Terminating orphaned " + info.name + " (pid " + String(processIdentifier) + ")")
            Darwin.kill(processIdentifier, SIGTERM)
            if !waitForExit(processIdentifier, timeout: timeout) {
                Darwin.kill(processIdentifier, SIGKILL)
                _ = waitForExit(processIdentifier, timeout: 1)
            }
        }
        try? FileManager.default.removeItem(atPath: pidFilePath)
    }

    static func pidFileContents(_ processIdentifier: pid_t, _ startTime: timeval) -> String {
        String(processIdentifier) + " " + String(startTime.tv_sec) + "." + String(startTime.tv_usec)
    }

    static func processInfo(_ processIdentifier: pid_t) -> (name: String, parent: pid_t, startTime: timeval)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processIdentifier]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (name, info.kp_eproc.e_ppid, info.kp_proc.p_starttime)
    }

    private static func waitForExit(_ processIdentifier: pid_t, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Darwin.kill(processIdentifier, 0) == 0 {
            if Date() >= deadline {
                return false
            }
            usleep(100_000)
        }
        return true
    }

    private static func resolveExecutable(_ executable: String, _ currentDirectoryPath: String) -> URL? {
        if !executable.contains("/") {
            let searchPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            for directory in searchPath.split(separator: ":") {
                let candidate = String(directory) + "/" + executable
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return URL(fileURLWithPath: candidate)
                }
            }
            return nil
        }
        return URL(fileURLWithPath: executable, relativeTo: URL(fileURLWithPath: currentDirectoryPath, isDirectory: true))
    }

    static func completeUTF8Length(_ data: Data) -> Int {
        var index = data.endIndex
        var continuationBytes = 0
        while index > data.startIndex, continuationBytes < 3 {
            index -= 1
            let byte = data[index]
            if byte & 0xC0 != 0x80 {
                let length = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
                return length > continuationBytes + 1 ? index - data.startIndex : data.count
            }
            continuationBytes += 1
        }
        return data.count
    }

    private func finishCommand(_ callback: (Int32, String?) -> Void) {
        let alreadyFinished = outputLock.withLock {
            defer { finished = true }
            return finished
        }
        guard !alreadyFinished else { return }

        pipe_err.fileHandleForReading.readabilityHandler = nil
        pipe_out.fileHandleForReading.readabilityHandler = nil
        stopWatchdog()
        if let pidFilePath {
            // A command that exits right away gets here while its pid file is being written: removing it must come last
            launchLock.withLock {
                try? FileManager.default.removeItem(atPath: pidFilePath)
            }
        }

        guard task.terminationStatus != 0 else {
            callback(0, nil)
            return
        }
        let output = readFromStandardError()
        guard task.terminationReason == .uncaughtSignal else {
            callback(task.terminationStatus, output)
            return
        }
        // What the command wrote before is not why it ended: often only warnings
        let reason = String(format: NSLocalizedString("Shell.terminatedBySignal", comment: ""), task.terminationStatus)
        callback(task.terminationStatus, output.isEmpty ? reason : reason + "\n\n" + output)
    }

    private func startWatchdog(for processIdentifier: pid_t) {
        let watchdog = Process()
        watchdog.executableURL = URL(fileURLWithPath: "/bin/sh")
        // macOS has no parent-death signal: only MacMulator writes this pipe, so its end of file means MacMulator is gone, even if killed
        watchdog.arguments = ["-c", "read -r _; kill -TERM \"$1\"", "sh", String(processIdentifier)]
        watchdog.standardInput = watchdogPipe
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        watchdog.terminationHandler = { [watchdogExited] _ in watchdogExited.signal() }
        do {
            try watchdog.run()
            self.watchdog = watchdog
        } catch {
            print("Could not start the watchdog of pid " + String(processIdentifier) + ": " + error.localizedDescription)
        }
    }

    private func stopWatchdog() {
        guard let watchdog = launchLock.withLock({ self.watchdog }) else { return }
        // Killed rather than released: once the command has exited, its pid may already belong to another process
        Darwin.kill(watchdog.processIdentifier, SIGKILL)
        // Not waitUntilExit: it can hang forever when the watchdog is killed right after it was launched
        _ = watchdogExited.wait(timeout: .now() + 2)
    }

    private func capture(_ pipe: Pipe, into captured: CapturedOutput) {
        streamsOpen.enter()
        pipe.fileHandleForReading.readabilityHandler = { fileHandle in
            let data = fileHandle.availableData
            let (text, closed) = self.append(data, to: captured)
            if !text.isEmpty {
                self.outputHandler?(text)
            }
            if closed {
                fileHandle.readabilityHandler = nil
                self.streamsOpen.leave()
            }
        }
    }

    private func append(_ data: Data, to captured: CapturedOutput) -> (text: String, closed: Bool) {
        outputLock.withLock {
            guard !captured.closed else { return ("", false) }
            captured.pending.append(data)
            // A chunk can end in the middle of a multi-byte character: its first bytes wait for the next chunk
            let length = data.isEmpty ? captured.pending.count : Shell.completeUTF8Length(captured.pending)
            let text = String(decoding: captured.pending.prefix(length), as: UTF8.self)
            captured.pending = Data(captured.pending.dropFirst(length))
            captured.text.append(text)
            output.append(text)
            captured.closed = data.isEmpty
            return (text, data.isEmpty)
        }
    }
}

private final class CapturedOutput {
    var text = ""
    var pending = Data()
    var closed = false
}
