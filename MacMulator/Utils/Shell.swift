//
//  Shell.swift
//  MacMulator
//
//  Created by Vale on 03/02/21.
//

import Foundation

class Shell {
    let task = Process()
    let pipe_out = Pipe()
    let pipe_err = Pipe()
    let pipe_in = Pipe()

    var stdout: String = ""
    var stderr: String = ""
    var output: String = ""

    /// Optional handler invoked with each new chunk of output (stdout or stderr) as soon as it is read.
    var outputHandler: ((String) -> Void)?

    var pidFilePath: String?

    var willWritePidFile: (() -> Void)?

    var isKillRequested: Bool {
        launchLock.withLock { killRequested }
    }

    private let launchLock = NSLock()
    private var killRequested = false
    private let completion = DispatchGroup()

    func runCommand(_ command: String, _ currentDirectoryPath: String, uponCompletion completionHandler: @escaping (Int32, String?) -> Void) {
        completion.enter()
        let callback = { (code: Int32, message: String?) in
            self.completion.leave()
            completionHandler(code, message)
        }
        DispatchQueue.global().async {
            self.task.currentDirectoryPath = currentDirectoryPath
            print("Running " + command + " in " + self.task.currentDirectoryPath)
            // No shell is involved: the command is split here and executed directly, so nothing in it is expanded or run as code
            guard let arguments = Shell.splitArguments(command), let executable = arguments.first else {
                callback(-1, String(format: NSLocalizedString("Shell.unsupportedCommand", comment: ""), command))
                return
            }
            var cancelled = false
            do {
                // Checked together with the launch: a kill that comes first must keep the command from starting at all
                try self.launchLock.withLock {
                    guard !self.killRequested else {
                        cancelled = true
                        return
                    }
                    guard !self.task.isRunning else {
                        self.completion.leave()
                        return
                    }
                    self.setupStandardOutput()
                    self.setupStandardError()

                    self.task.executableURL = Shell.resolveExecutable(executable, currentDirectoryPath)
                    self.task.arguments = Array(arguments.dropFirst())

                    self.task.terminationHandler = { _ in
                        self.pipe_err.fileHandleForReading.readabilityHandler = nil
                        self.pipe_out.fileHandleForReading.readabilityHandler = nil
                        self.pipe_in.fileHandleForWriting.writeabilityHandler = nil
                        if let pidFilePath = self.pidFilePath {
                            // A command that exits right away gets here while its pid file is being written: removing it must come last
                            self.launchLock.withLock {
                                try? FileManager.default.removeItem(atPath: pidFilePath)
                            }
                        }

                        callback(self.task.terminationStatus, self.task.terminationStatus != 0 ? self.readFromStandardError() : nil)
                    }
                    try self.task.run()
                    if let pidFilePath = self.pidFilePath, let info = Shell.processInfo(self.task.processIdentifier) {
                        self.willWritePidFile?()
                        try? Shell.pidFileContents(self.task.processIdentifier, info.startTime).write(toFile: pidFilePath, atomically: true, encoding: .utf8)
                    }
                }
                if cancelled {
                    callback(0, nil)
                }
            } catch {
                print(error.localizedDescription)
                self.stderr.append(contentsOf: error.localizedDescription)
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

    func writeToStandardInput(_ command: String) {
        if let data = command.data(using: .utf8) {
            pipe_in.fileHandleForWriting.write(data)
        }
    }

    func readFromStandardOutput() -> String {
        stdout
    }

    func readFromStandardError() -> String {
        stderr
    }

    func readFromConsole() -> String {
        output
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

    private func setupStandardOutput() {
        task.standardOutput = pipe_out
        pipe_out.fileHandleForReading.readabilityHandler = { fileHandle in
            let availableData = fileHandle.availableData
            let newOutput = String(data: availableData, encoding: .utf8)
            if let out = newOutput, !out.isEmpty {
                self.stdout.append(contentsOf: out)
                self.output.append(contentsOf: out)
                self.outputHandler?(out)
            }
        }
    }

    private func setupStandardError() {
        task.standardError = pipe_err
        pipe_err.fileHandleForReading.readabilityHandler = { fileHandle in
            let availableData = fileHandle.availableData
            let newOutput = String(data: availableData, encoding: .utf8)
            if let out = newOutput, !out.isEmpty {
                self.stderr.append(contentsOf: out)
                self.output.append(contentsOf: out)
                self.outputHandler?(out)
            }
        }
    }
}
