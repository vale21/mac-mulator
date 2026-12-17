//
//  SerialConsoleTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class SerialConsoleTest: XCTestCase {
    private var pipe: Pipe!

    override func setUp() {
        pipe = Pipe()
    }

    func testReaderDeliversDataAndReportsTheClose() throws {
        var received = Data()
        let gotData = expectation(description: "Data received")
        let closed = expectation(description: "Console closed")
        let reader = SerialPortReader(fileHandle: pipe.fileHandleForReading, onData: { data in
            XCTAssertTrue(Thread.isMainThread)
            received.append(data)
            if received == Data("login: ".utf8) {
                gotData.fulfill()
            }
        }, onClose: {
            closed.fulfill()
        })

        try pipe.fileHandleForWriting.write(contentsOf: Data("login: ".utf8))
        wait(for: [gotData], timeout: 2)
        try pipe.fileHandleForWriting.close()
        wait(for: [closed], timeout: 2)
        _ = reader
    }

    func testCancelledReaderDeliversNothing() throws {
        let gotData = expectation(description: "Data received")
        gotData.isInverted = true
        let reader = SerialPortReader(fileHandle: pipe.fileHandleForReading, onData: { _ in gotData.fulfill() }, onClose: {})

        reader.cancel()
        try pipe.fileHandleForWriting.write(contentsOf: Data("ignored".utf8))

        wait(for: [gotData], timeout: 0.3)
    }

    func testWriterMakesTheDescriptorNonBlocking() throws {
        let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))

        XCTAssertNotEqual(0, fcntl(pipe.fileHandleForWriting.fileDescriptor, F_GETFL) & O_NONBLOCK)
        writer.cancel()
    }

    func testWriterSendsDataInOrder() throws {
        let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))

        writer.send(Data("ls ".utf8))
        writer.send(Data())
        writer.send(Data("-la\n".utf8))

        XCTAssertEqual(Data("ls -la\n".utf8), read(count: 7))
        writer.cancel()
    }

    func testWriterWaitsForRoomInAFullPipe() throws {
        let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))
        // Far more than a pipe holds: the writer keeps the rest until the reader makes room
        let data = Data((0 ..< 200_000).map { UInt8($0 % 251) })

        writer.send(data)

        XCTAssertEqual(data, read(count: data.count))
        writer.cancel()
    }

    func testWriterDropsWhatExceedsItsBuffer() throws {
        let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))

        writer.send(Data(count: 256 * 1024 + 1))
        writer.send(Data("x".utf8))

        XCTAssertEqual(Data("x".utf8), read(count: 1))
        XCTAssertEqual(Data(), read(count: 1, timeout: 0.2))
        writer.cancel()
    }

    func testCancelledWriterSendsNothingMore() throws {
        let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))
        writer.send(Data("before".utf8))
        XCTAssertEqual(Data("before".utf8), read(count: 6))

        writer.cancel()
        writer.cancel()
        writer.send(Data("after".utf8))

        XCTAssertEqual(Data(), read(count: 5, timeout: 0.2))
    }

    func testIdleWriterCanBeReleased() throws {
        weak var released: SerialPortWriter?
        do {
            let writer = try XCTUnwrap(SerialPortWriter(fileHandle: pipe.fileHandleForWriting, label: "test"))
            released = writer
        }
        // A suspended dispatch source that is released without being resumed crashes the process
        XCTAssertNil(released)
    }

    /// Reads up to count bytes from the pipe, waiting at most timeout seconds for them
    private func read(count: Int, timeout: TimeInterval = 5) -> Data {
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        var data = Data()
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 65536)
        while data.count < count, Date() < deadline {
            let read = Darwin.read(descriptor, &buffer, min(buffer.count, count - data.count))
            if read > 0 {
                data.append(contentsOf: buffer[0 ..< read])
            } else {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        return data
    }
}
