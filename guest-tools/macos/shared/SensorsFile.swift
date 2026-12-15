// The last snapshot of the sensors of the Mac, that macmulator-sensors-agent keeps in /var/run/macmulator-host-sensors
// (see docs/host-sensors.md): "key=value" lines. MACMULATOR_SENSORS_FILE replaces the path, for testing.

import Foundation

enum SensorsFile {
    static let path = ProcessInfo.processInfo.environment["MACMULATOR_SENSORS_FILE"] ?? "/var/run/macmulator-host-sensors"

    /// Nil when MacMulator sends nothing, or stopped: old values would be misleading
    static func read(now: Date = Date()) -> [String: String]? {
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              now.timeIntervalSince(modified) < 30,
              let snapshot = try? String(contentsOfFile: path, encoding: .utf8)
        else { return nil }
        return parse(snapshot)
    }

    static func parse(_ snapshot: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in snapshot.split(separator: "\n") {
            guard let equals = line.firstIndex(of: "=") else { continue }
            values[String(line[..<equals])] = String(line[line.index(after: equals)...])
        }
        return values
    }
}

/// Calls back at every snapshot, and every 5 seconds, which also notices that the snapshots have stopped
final class SensorsFileWatcher {
    private var directorySource: DispatchSourceFileSystemObject?
    private var timer: Timer?

    init(_ changed: @escaping () -> Void) {
        // Every snapshot replaces the file: the folder tells at once, the old file would not
        let descriptor = open((SensorsFile.path as NSString).deletingLastPathComponent, O_EVTONLY)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
            source.setEventHandler(handler: changed)
            source.setCancelHandler { close(descriptor) }
            source.resume()
            directorySource = source
        }
        // In the common modes, also while a menu is open
        let timer = Timer(timeInterval: 5, repeats: true) { _ in changed() }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
