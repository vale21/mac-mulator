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

    func runCommand(_ command: String, _ currentDirectoryPath: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        DispatchQueue.global().async {
            self.task.currentDirectoryPath = currentDirectoryPath
            print("Running " + command + " in " + self.task.currentDirectoryPath)
            // No shell is involved: the command is split here and executed directly, so nothing in it is expanded or run as code
            guard let arguments = Shell.splitArguments(command), let executable = arguments.first else {
                callback(-1, String(format: NSLocalizedString("Shell.unsupportedCommand", comment: ""), command))
                return
            }
            do {
                if !self.task.isRunning {
                    self.setupStandardOutput()
                    self.setupStandardError()

                    self.task.executableURL = Shell.resolveExecutable(executable, currentDirectoryPath)
                    self.task.arguments = Array(arguments.dropFirst())

                    self.task.terminationHandler = { _ in
                        self.pipe_err.fileHandleForReading.readabilityHandler = nil
                        self.pipe_out.fileHandleForReading.readabilityHandler = nil
                        self.pipe_in.fileHandleForWriting.writeabilityHandler = nil

                        callback(self.task.terminationStatus, self.task.terminationStatus != 0 ? self.readFromStandardError() : nil)
                    }
                    try self.task.run()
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

    func kill() {
        task.terminate()
    }

    func waitForCommand() {
        task.waitUntilExit()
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
