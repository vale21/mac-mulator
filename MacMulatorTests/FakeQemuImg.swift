//
//  FakeQemuImg.swift
//  MacMulatorTests
//

import Foundation
@testable import MacMulator

/// A Qemu folder with a qemu-img script that logs its arguments, creates the images it is asked for, copies the
/// converted ones and prints the info it is given
final class FakeQemuImg {
    let folder: URL

    init(in root: URL) throws {
        folder = root.appendingPathComponent("Fake Qemu")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = folder.appendingPathComponent(QemuConstants.QEMU_IMG)
        try """
        #!/bin/sh
        dir=$(dirname "$0")
        for a in "$@"; do printf '%s\\n' "$a" >> "$dir/log"; done
        echo "--" >> "$dir/log"
        if [ -f "$dir/stderr" ]; then cat "$dir/stderr" >&2; fi
        if [ -f "$dir/exit-code" ]; then exit $(cat "$dir/exit-code"); fi
        eval "last=\\${$#}"
        case "$1" in
        create) : > "$last" ;;
        convert) eval "src=\\${$(($# - 1))}"; printf '    (0.00/100%%)\\r    (50.00/100%%)\\r'; cp "$src" "$last"; printf '    (100.00/100%%)\\n' ;;
        info) if [ "$2" = "--output=json" ]; then cat "$dir/info.json"; else cat "$dir/info.txt"; fi ;;
        esac
        exit 0
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    var path: String {
        folder.path
    }

    var invocations: [[String]] {
        guard let log = try? String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8) else { return [] }
        return log.split(separator: "\n", omittingEmptySubsequences: false)
            .split(separator: "--")
            .map { $0.map(String.init) }
            .filter { !$0.isEmpty && $0 != [""] }
    }

    func setInfo(_ text: String) throws {
        try text.write(to: folder.appendingPathComponent("info.txt"), atomically: true, encoding: .utf8)
    }

    func setJSONInfo(_ text: String) throws {
        try text.write(to: folder.appendingPathComponent("info.json"), atomically: true, encoding: .utf8)
    }

    func fail(exitCode: Int32, message: String) throws {
        try String(exitCode).write(to: folder.appendingPathComponent("exit-code"), atomically: true, encoding: .utf8)
        try message.write(to: folder.appendingPathComponent("stderr"), atomically: true, encoding: .utf8)
    }
}
