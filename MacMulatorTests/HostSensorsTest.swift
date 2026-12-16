//
//  HostSensorsTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class HostSensorsTest: XCTestCase {
    private var sharingPreference: Any?

    override func setUp() {
        sharingPreference = UserDefaults.standard.object(forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS)
        UserDefaults.standard.set(true, forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS)
    }

    override func tearDown() {
        UserDefaults.standard.set(sharingPreference, forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS)
    }

    func testDesktopMacWithoutSensors() {
        XCTAssertEqual("macmulator-sensors 1\nbattery.present=0\n\n", HostSensorsSnapshot().serialized())
    }

    func testFullBattery() {
        var snapshot = HostSensorsSnapshot()
        snapshot.acOnline = false
        snapshot.battery = .init(percent: 87, state: .discharging, minutesToEmpty: 312, minutesToFull: nil, cycleCount: 140, temperature: 30.46,
                                 health: .good, voltage: 12650, current: -1450, fullCapacity: 6200, designCapacity: 6500)

        XCTAssertEqual("""
        macmulator-sensors 1
        ac.online=0
        battery.present=1
        battery.percent=87
        battery.state=discharging
        battery.minutes_to_empty=312
        battery.cycles=140
        battery.temperature=30.5
        battery.health=good
        battery.voltage=12650
        battery.current=-1450
        battery.full_capacity=6200
        battery.design_capacity=6500


        """, snapshot.serialized())
    }

    func testChargingBatteryWithOnlyTheRequiredValues() {
        var snapshot = HostSensorsSnapshot()
        snapshot.acOnline = true
        snapshot.battery = .init(percent: 40, state: .notCharging, minutesToFull: 55)

        XCTAssertEqual("macmulator-sensors 1\nac.online=1\nbattery.present=1\nbattery.percent=40\nbattery.state=not_charging\nbattery.minutes_to_full=55\n\n", snapshot.serialized())
    }

    func testTemperaturesAndFans() {
        var snapshot = HostSensorsSnapshot()
        snapshot.temperatures = [.init(key: "TC0P", celsius: 48.25), .init(key: "Tp0#é", celsius: -2)]
        snapshot.namedTemperatures = [.init(name: "pACC MTR Temp Sensor0", celsius: 51), .init(name: "GPU-1.température", celsius: 40.04)]
        snapshot.fans = [.init(index: 0, rpm: 1200.56, minimumRpm: 1000, maximumRpm: 5500), .init(index: 1, rpm: 0)]

        let lines = snapshot.serialized().components(separatedBy: "\n")

        XCTAssertEqual([
            "macmulator-sensors 1",
            "battery.present=0",
            "temp.TC0P=48.2",
            "temp.Tp0=-2.0",
            "sensor.0.name=pACC_MTR_Temp_Sensor0",
            "sensor.0.celsius=51.0",
            "sensor.1.name=GPU-1.temp_rature",
            "sensor.1.celsius=40.0",
            "fan.0.rpm=1200.6",
            "fan.0.min=1000.0",
            "fan.0.max=5500.0",
            "fan.1.rpm=0.0",
            "",
            "",
        ], lines)
    }

    func testNumbersIgnoreTheLocale() {
        var snapshot = HostSensorsSnapshot()
        snapshot.temperatures = [.init(key: "TA0P", celsius: 1234.5)]

        XCTAssertTrue(snapshot.serialized().contains("temp.TA0P=1234.5\n"))
    }

    func testPublisherSendsSnapshotsToTheGuest() throws {
        let received = expectation(description: "snapshot")
        var lines: [String] = []
        let server = try FakeSocketServer { client in
            // The snapshot is preceded by an empty line, and ends with one
            XCTAssertEqual("", try client.readLine())
            var line = try client.readLine()
            while !line.isEmpty {
                lines.append(line)
                line = try client.readLine()
            }
            received.fulfill()
        }
        let publisher = HostSensorsPublisher(unixSocketPath: server.path, isRunning: { true })

        publisher.start()
        wait(for: [received], timeout: 10)
        publisher.stop()
        server.finish()

        XCTAssertEqual("macmulator-sensors 1", lines.first)
        XCTAssertTrue(lines.contains { $0.hasPrefix("battery.present=") })
    }

    func testPublisherDoesNotConnectWhileTheVMIsNotRunning() throws {
        let connected = expectation(description: "connection")
        connected.isInverted = true
        let publisher = HostSensorsPublisher(connector: { completion in
            connected.fulfill()
            completion(nil)
        }, isRunning: { false })

        publisher.start()
        wait(for: [connected], timeout: 3)
        publisher.stop()
    }

    func testPublisherDoesNothingWhenSharingIsOff() {
        UserDefaults.standard.set(false, forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS)
        let connected = expectation(description: "connection")
        connected.isInverted = true
        let publisher = HostSensorsPublisher(connector: { completion in
            connected.fulfill()
            completion(nil)
        }, isRunning: { true })

        XCTAssertFalse(HostSensorsPublisher.isEnabled)
        publisher.start()
        wait(for: [connected], timeout: 3)
        publisher.stop()
    }

    func testStopClosesTheConnection() throws {
        var descriptors: [Int32] = [0, 0]
        XCTAssertEqual(0, socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors))
        defer { close(descriptors[1]) }
        let closed = expectation(description: "closed")
        let firstSnapshot = expectation(description: "first snapshot")
        let publisher = HostSensorsPublisher(connector: { completion in
            completion(HostSensorsPublisher.Connection(fileDescriptor: descriptors[0], close: {
                close(descriptors[0])
                closed.fulfill()
            }))
        }, isRunning: { true })
        DispatchQueue.global().async {
            var buffer = [UInt8](repeating: 0, count: 64)
            if read(descriptors[1], &buffer, buffer.count) > 0 {
                firstSnapshot.fulfill()
            }
        }

        publisher.start()
        wait(for: [firstSnapshot], timeout: 10)
        publisher.stop()

        wait(for: [closed], timeout: 5)
    }
}
