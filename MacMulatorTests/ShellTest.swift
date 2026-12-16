//
//  ShellTest.swift
//  MacMulatorTests
//
//  Created by Vale on 05/12/26.
//

@testable import MacMulator
import XCTest

class ShellTest: XCTestCase {
    var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ShellTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
        temporaryDirectory = nil
    }

    func testSplitArgumentsSplitsOnWhitespace() throws {
        XCTAssertEqual(["cp", "-c", "-R", "source", "destination"], Shell.splitArguments("cp -c  -R\tsource\n destination"))
    }

    func testSplitArgumentsOfEmptyCommand() throws {
        XCTAssertEqual([], Shell.splitArguments(""))
        XCTAssertEqual([], Shell.splitArguments("  \t\n "))
    }

    func testSplitArgumentsHandlesQuotingAndLineContinuations() throws {
        let command = "/opt/qemu/qemu-system-x86_64 \\\n    -drive file=/VMs/My\\ VM/disk.qcow2,index=0 \\\n    -prom-env 'auto-boot?=true' -name \"a \\\"b\\\"\" ''"

        XCTAssertEqual(["/opt/qemu/qemu-system-x86_64", "-drive", "file=/VMs/My VM/disk.qcow2,index=0", "-prom-env", "auto-boot?=true", "-name", "a \"b\"", ""], Shell.splitArguments(command))
    }

    func testSplitArgumentsKeepsBackslashEscapedCharacters() throws {
        XCTAssertEqual(["a;b", "$HOME", "(x)", "a|b", "`c`", "a\\b"], Shell.splitArguments("a\\;b \\$HOME \\(x\\) a\\|b \\`c\\` a\\\\b"))
    }

    func testSplitArgumentsKeepsSingleQuotedTextLiteral() throws {
        XCTAssertEqual(["$(touch pwned); rm -rf ~ | `id` & \\n \"x\""], Shell.splitArguments("'$(touch pwned); rm -rf ~ | `id` & \\n \"x\"'"))
    }

    func testSplitArgumentsHandlesEscapesInDoubleQuotes() throws {
        XCTAssertEqual(["a\"b", "a\\b", "a$b", "a`b", "ab", "a\\nb"], Shell.splitArguments("\"a\\\"b\" \"a\\\\b\" \"a\\$b\" \"a\\`b\" \"a\\\nb\" \"a\\nb\""))
    }

    func testSplitArgumentsJoinsAdjacentQuotedParts() throws {
        XCTAssertEqual(["file='/VMs/Bob's'.img,format=raw"], Shell.splitArguments("file=\"'\"'/VMs/Bob'\"'\"'s'\"'\".img,format=raw"))
        XCTAssertEqual(["-drive", "file=/VMs/My VM/disk.img,format=raw"], Shell.splitArguments("-drive file='/VMs/My VM/disk.img',format=raw"))
    }

    func testSplitArgumentsKeepsEmptyQuotedArguments() throws {
        XCTAssertEqual(["a", "", "", "b"], Shell.splitArguments("a '' \"\" b"))
    }

    func testSplitArgumentsKeepsGlobsAndTildesLiteral() throws {
        XCTAssertEqual(["ls", "*.img", "~", "disk?.qcow2", "#comment"], Shell.splitArguments("ls *.img ~ disk?.qcow2 #comment"))
    }

    func testSplitArgumentsRejectsShellSyntax() throws {
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 ; touch /tmp/pwned"))
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 -drive file=$(touch /tmp/pwned)"))
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 -drive \"file=`touch /tmp/pwned`\""))
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 | cat"))
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 > /tmp/out"))
        XCTAssertNil(Shell.splitArguments("/opt/qemu/qemu-system-x86_64 -name 'unclosed"))
    }

    func testSplitArgumentsRejectsEveryUnquotedOperator() throws {
        for character in [";", "&", "|", "<", ">", "(", ")", "$", "`"] {
            XCTAssertNil(Shell.splitArguments("echo a" + character + "b"), character)
        }
    }

    func testSplitArgumentsRejectsExpansionsInDoubleQuotes() throws {
        XCTAssertNil(Shell.splitArguments("echo \"$HOME\""))
        XCTAssertNil(Shell.splitArguments("echo \"$(id)\""))
        XCTAssertNil(Shell.splitArguments("echo \"`id`\""))
    }

    func testSplitArgumentsRejectsUnterminatedInput() throws {
        XCTAssertNil(Shell.splitArguments("echo \"unclosed"))
        XCTAssertNil(Shell.splitArguments("echo 'unclosed"))
        XCTAssertNil(Shell.splitArguments("echo trailing\\"))
    }

    func testShellQuotedPathsAreSplitBack() throws {
        let paths = [
            "/VMs/Bob's Linux.macvm/disk.qcow2",
            "/VMs/$(touch pwned)/disk.img",
            "/VMs/a;b|c&d`e`/\"f\" (g)/disk.img",
            "/VMs/back\\slash/new\nline/disk.img",
            "/VMs/''/'/disk.img",
            "",
        ]

        for path in paths {
            XCTAssertEqual(["cp", path, "file=" + path + ",format=raw"], Shell.splitArguments("cp " + Utils.shellQuote(path) + " file=" + Utils.shellQuote(path) + ",format=raw"), path)
        }
    }

    func testQemuCommandKeepsMaliciousDrivePathsAsSingleArguments() throws {
        let diskPath = "/VMs/Bob's VM/$(touch pwned).qcow2"
        let usbPath = "/VMs/\"; touch pwned; \"/usb.img"
        let cdromPath = "/VMs/`touch pwned`/cd.iso"
        let command = QemuCommandBuilder(qemuPath: "/opt/qemu dir", architecture: QemuConstants.ARCH_X64)
            .withDrive(file: diskPath, format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)
            .withDrive(file: usbPath, format: QemuConstants.FORMAT_RAW, index: 1, media: QemuConstants.MEDIATYPE_USB)
            .withDrive(file: cdromPath, format: QemuConstants.FORMAT_RAW, index: 2, media: QemuConstants.MEDIATYPE_USB_CDROM)
            .build()

        let arguments = try XCTUnwrap(Shell.splitArguments(command))

        XCTAssertEqual("/opt/qemu dir/" + QemuConstants.ARCH_X64, arguments.first)
        XCTAssertTrue(arguments.contains("file=" + diskPath + ",format=qcow2,index=0,media=disk"))
        XCTAssertTrue(arguments.contains("if=none,media=disk,id=drive1,file=" + usbPath + ",cache=writethrough"))
        XCTAssertTrue(arguments.contains("if=none,format=raw,media=cdrom,id=drive2,file.filename=" + cdromPath + ",file.locking=off,readonly=on"))
    }

    func testQemuImgCommandKeepsPathsAsSingleArguments() throws {
        let sourcePath = "/VMs/Bob's VM/disk.qcow2"
        let targetPath = "/VMs/$(touch pwned)/disk.img"
        let command = QemuImgCommandBuilder(qemuPath: "/opt/qemu dir")
            .withCommand(QemuConstants.IMAGE_CMD_CONVERT)
            .withFormat(QemuConstants.FORMAT_QCOW2)
            .withTargetFormat(QemuConstants.FORMAT_RAW)
            .withName(sourcePath)
            .withTargetName(targetPath)
            .build()

        XCTAssertEqual(["/opt/qemu dir/" + QemuConstants.QEMU_IMG, "convert", "-f", "qcow2", "-O", "raw", sourcePath, targetPath], Shell.splitArguments(command))
    }

    func testRunCommandDoesNotInterpretSubstitutions() throws {
        let fileName = "$(touch injected)'s `touch injected` file"

        let result = runCommand("touch " + Utils.shellQuote(fileName))

        XCTAssertEqual(0, result.code)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent(fileName).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("injected").path))
    }

    func testRunCommandRefusesShellSyntaxWithoutRunningAnything() throws {
        let result = runCommand("touch first ; touch second")

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("first").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("second").path))
    }

    func testRunCommandRunsInTheGivenDirectory() throws {
        let result = runCommand("touch relative-file")

        XCTAssertEqual(0, result.code)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("relative-file").path))
    }

    func testRunCommandAcceptsAbsoluteExecutablePaths() throws {
        let result = runCommand("/usr/bin/touch " + Utils.shellQuote(temporaryDirectory.appendingPathComponent("absolute file").path))

        XCTAssertEqual(0, result.code)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("absolute file").path))
    }

    func testRunCommandRunsRelativeExecutablesFromTheGivenDirectory() throws {
        let script = temporaryDirectory.appendingPathComponent("script.sh")
        try "#!/bin/sh\ntouch \"$1\"\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let result = runCommand("./script.sh 'created by script'")

        XCTAssertEqual(0, result.code)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent("created by script").path))
    }

    func testRunCommandReportsFailures() throws {
        let result = runCommand("ls " + Utils.shellQuote(temporaryDirectory.appendingPathComponent("missing").path))

        XCTAssertNotEqual(0, result.code)
        XCTAssertNotNil(result.message)
    }

    func testRunCommandReportsMissingExecutables() throws {
        let result = runCommand("/nonexistent/executable --flag")

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
    }

    func testRunCommandReportsEmptyCommands() throws {
        let result = runCommand("   ")

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
    }

    func testRunCommandWritesThePidFileWhileRunning() throws {
        let pidFile = temporaryDirectory.appendingPathComponent("sleep.pid").path
        let shell = Shell()
        shell.pidFilePath = pidFile
        let completed = expectation(description: "sleep")
        shell.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })

        XCTAssertTrue(waitUntil { FileManager.default.fileExists(atPath: pidFile) })
        let startTime = try XCTUnwrap(Shell.processInfo(shell.task.processIdentifier)).startTime
        XCTAssertEqual(Shell.pidFileContents(shell.task.processIdentifier, startTime), try String(contentsOfFile: pidFile, encoding: .utf8))

        shell.kill()
        wait(for: [completed], timeout: 10)
        XCTAssertFalse(FileManager.default.fileExists(atPath: pidFile))
    }

    func testCommandExitingBeforeItsPidFileIsWrittenLeavesNoPidFile() throws {
        let pidFile = temporaryDirectory.appendingPathComponent("short.pid").path
        let shell = Shell()
        shell.pidFilePath = pidFile
        // The command exits while its pid file is about to be written
        shell.willWritePidFile = { usleep(500_000) }
        let completed = expectation(description: "sleep")
        shell.runCommand("/bin/sleep 0.05", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })
        wait(for: [completed], timeout: 10)
        usleep(700_000)

        XCTAssertFalse(FileManager.default.fileExists(atPath: pidFile))
    }

    func testKillEscalatesToSigkillWhenSigtermIsIgnored() throws {
        let shell = Shell()
        let completed = expectation(description: "perl")
        shell.runCommand("/usr/bin/perl -e '$SIG{TERM} = \"IGNORE\"; print \"ready\\n\"; $| = 1; sleep 30'", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })
        XCTAssertTrue(waitUntil { shell.readFromStandardOutput().contains("ready") })

        shell.kill(escalatingAfter: 0.5)

        wait(for: [completed], timeout: 10)
        XCTAssertEqual(.uncaughtSignal, shell.task.terminationReason)
        XCTAssertEqual(SIGKILL, shell.task.terminationStatus)
    }

    func testCommandKilledBySignalReportsTheSignalBeforeItsOutput() throws {
        let shell = Shell()
        let completed = expectation(description: "perl")
        var result: (code: Int32, message: String?) = (0, nil)
        shell.runCommand("/usr/bin/perl -e 'print STDERR \"warning: something\\n\"; kill 9, $$'", temporaryDirectory.path, uponCompletion: { code, message in
            result = (code, message)
            completed.fulfill()
        })

        wait(for: [completed], timeout: 10)
        XCTAssertEqual(SIGKILL, result.code)
        let reason = String(format: NSLocalizedString("Shell.terminatedBySignal", comment: ""), SIGKILL)
        XCTAssertEqual(reason + "\n\nwarning: something\n", result.message)
    }

    func testKillBeforeLaunchKeepsTheCommandFromStarting() throws {
        let marker = temporaryDirectory.appendingPathComponent("started")
        let shell = Shell()
        shell.kill()
        let completed = expectation(description: "touch")
        var result: (code: Int32, message: String?) = (-1, "")
        shell.runCommand("/usr/bin/touch " + Utils.shellQuote(marker.path), temporaryDirectory.path, uponCompletion: { code, message in
            result = (code, message)
            completed.fulfill()
        })

        wait(for: [completed], timeout: 10)
        XCTAssertEqual(0, result.code)
        XCTAssertNil(result.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertTrue(shell.isKillRequested)
    }

    func testWaitUntilFinishedReturnsOnceTheKilledCommandExited() throws {
        let shell = Shell()
        shell.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { _, _ in })
        XCTAssertTrue(waitUntil { shell.isRunning() })

        shell.kill()
        shell.waitUntilFinished()

        XCTAssertFalse(shell.isRunning())
    }

    func testWaitUntilFinishedReturnsWhenTheCommandDidNotStart() throws {
        let neverRun = Shell()
        neverRun.waitUntilFinished()

        let failed = Shell()
        failed.runCommand("/nonexistent/executable", temporaryDirectory.path, uponCompletion: { _, _ in })
        failed.waitUntilFinished()

        let cancelled = Shell()
        cancelled.kill()
        cancelled.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { _, _ in })
        cancelled.waitUntilFinished()
        XCTAssertFalse(cancelled.isRunning())
    }

    func testRunCommandReturnsAllTheOutputOnCompletion() throws {
        let shell = Shell()
        let completed = expectation(description: "perl")
        var message: String?
        shell.runCommand("/usr/bin/perl -e 'print \"o\" x 200000; print STDERR \"e\" x 200000; print STDERR \"end\"; exit 3'", temporaryDirectory.path, uponCompletion: { _, errorMessage in
            message = errorMessage
            completed.fulfill()
        })
        wait(for: [completed], timeout: 10)

        XCTAssertEqual(200_000, shell.readFromStandardOutput().count)
        XCTAssertEqual(200_003, shell.readFromStandardError().count)
        XCTAssertTrue(try XCTUnwrap(message).hasSuffix("end"))
        XCTAssertEqual(400_003, shell.readFromConsole().count)
    }

    func testRunCommandKeepsMultiByteCharactersSplitAcrossChunks() throws {
        let shell = Shell()
        let completed = expectation(description: "perl")
        var chunks: [String] = []
        shell.outputHandler = { chunks.append($0) }
        shell.runCommand("/usr/bin/perl -e '$| = 1; print \"\\xC3\"; select(undef, undef, undef, 0.3); print \"\\xA8\\xE2\\x82\"; select(undef, undef, undef, 0.3); print \"\\xAC\"'", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })
        wait(for: [completed], timeout: 10)

        XCTAssertEqual("è€", shell.readFromStandardOutput())
        XCTAssertEqual("è€", chunks.joined())
    }

    func testRunCommandCompletesWhenTheShellWasAlreadyLaunched() throws {
        let shell = Shell()
        let first = expectation(description: "first")
        shell.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { _, _ in first.fulfill() })
        XCTAssertTrue(waitUntil { shell.isRunning() })

        let second = expectation(description: "second")
        var result: (code: Int32, message: String?) = (0, nil)
        shell.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { code, message in
            result = (code, message)
            second.fulfill()
        })
        wait(for: [second], timeout: 10)

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
        shell.kill()
        wait(for: [first], timeout: 10)
        shell.waitUntilFinished()
    }

    func testCompleteUTF8LengthLeavesOutIncompleteCharacters() throws {
        XCTAssertEqual(0, Shell.completeUTF8Length(Data()))
        XCTAssertEqual(3, Shell.completeUTF8Length(Data("abc".utf8)))
        XCTAssertEqual(3, Shell.completeUTF8Length(Data([0x61, 0xC3, 0xA8])))
        XCTAssertEqual(1, Shell.completeUTF8Length(Data([0x61, 0xC3])))
        XCTAssertEqual(1, Shell.completeUTF8Length(Data([0x61, 0xE2, 0x82])))
        XCTAssertEqual(4, Shell.completeUTF8Length(Data([0x61, 0xE2, 0x82, 0xAC])))
        XCTAssertEqual(0, Shell.completeUTF8Length(Data([0xF0, 0x9F, 0x98])))
        XCTAssertEqual(4, Shell.completeUTF8Length(Data([0xF0, 0x9F, 0x98, 0x80])))
    }

    func testTerminateOrphanedProcessKillsProcessesAdoptedByLaunchd() throws {
        let orphan = try startOrphanedSleep()
        let pidFile = temporaryDirectory.appendingPathComponent("orphan.pid").path
        try Shell.pidFileContents(orphan, XCTUnwrap(Shell.processInfo(orphan)).startTime).write(toFile: pidFile, atomically: true, encoding: .utf8)

        Shell.terminateOrphanedProcess(pidFilePath: pidFile, namePrefix: "sleep")

        XCTAssertNotEqual(0, Darwin.kill(orphan, 0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pidFile))
    }

    func testTerminateOrphanedProcessSparesProcessesThatReusedThePid() throws {
        let orphan = try startOrphanedSleep()
        defer { Darwin.kill(orphan, SIGKILL) }
        var startTime = try XCTUnwrap(Shell.processInfo(orphan)).startTime
        startTime.tv_sec -= 60
        let pidFile = temporaryDirectory.appendingPathComponent("reused.pid").path
        try Shell.pidFileContents(orphan, startTime).write(toFile: pidFile, atomically: true, encoding: .utf8)

        Shell.terminateOrphanedProcess(pidFilePath: pidFile, namePrefix: "sleep")

        XCTAssertEqual(0, Darwin.kill(orphan, 0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pidFile))
    }

    func testTerminateOrphanedProcessSparesProcessesStillOwned() throws {
        let shell = Shell()
        let pidFile = temporaryDirectory.appendingPathComponent("owned.pid").path
        shell.pidFilePath = pidFile
        let completed = expectation(description: "sleep")
        shell.runCommand("/bin/sleep 30", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })
        XCTAssertTrue(waitUntil { FileManager.default.fileExists(atPath: pidFile) })

        Shell.terminateOrphanedProcess(pidFilePath: pidFile, namePrefix: "sleep")

        XCTAssertTrue(shell.isRunning())
        XCTAssertTrue(FileManager.default.fileExists(atPath: pidFile))
        shell.kill()
        wait(for: [completed], timeout: 10)
    }

    func testTerminateOrphanedProcessRemovesStalePidFiles() throws {
        let pidFile = temporaryDirectory.appendingPathComponent("stale.pid").path
        try "99999999".write(toFile: pidFile, atomically: true, encoding: .utf8)

        Shell.terminateOrphanedProcess(pidFilePath: pidFile, namePrefix: "qemu-system")

        XCTAssertFalse(FileManager.default.fileExists(atPath: pidFile))
    }

    private func startOrphanedSleep() throws -> pid_t {
        let shell = Shell()
        let completed = expectation(description: "sh")
        shell.runCommand("/bin/sh -c '/bin/sleep 30 > /dev/null 2>&1 & echo $!'", temporaryDirectory.path, uponCompletion: { _, _ in completed.fulfill() })
        wait(for: [completed], timeout: 10)
        let orphan = try XCTUnwrap(pid_t(shell.readFromStandardOutput().trimmingCharacters(in: .whitespacesAndNewlines)))
        // sh prints the pid right after the fork: on a slow machine the child is not yet sleep, nor adopted by launchd
        XCTAssertTrue(waitUntil {
            guard let info = Shell.processInfo(orphan) else { return false }
            return info.name == "sleep" && info.parent == 1
        })
        return orphan
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                return false
            }
            usleep(50000)
        }
        return true
    }

    private func runCommand(_ command: String) -> (code: Int32, message: String?) {
        let completed = expectation(description: command)
        var result: (code: Int32, message: String?) = (0, nil)
        Shell().runCommand(command, temporaryDirectory.path, uponCompletion: { code, message in
            result = (code, message)
            completed.fulfill()
        })
        wait(for: [completed], timeout: 10)
        return result
    }
}
