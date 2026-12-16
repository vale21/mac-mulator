//
//  SHA512CryptTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class SHA512CryptTest: XCTestCase {
    func testReferenceVector() {
        XCTAssertEqual("$6$saltstring$svn8UoSVapNtMuq1ukKS4tPQd8iKwSMHWjl/O817G3uBnIFNjnQJuesI68u4OTLiBFdcbYEdFCoEOfaS35inz1",
                       SHA512Crypt.hash("Hello world!", salt: "saltstring"))
    }

    func testNonAsciiPasswordAndShortSalt() {
        XCTAssertEqual("$6$a$pk4Q.nNVUMwLAUi4yXO/XZMQpX9LRILLdJidXuYjMD9XDRCxg0xHlgbOIe8R0YfwwVOuIpmcq3ZpugPYy5ub10",
                       SHA512Crypt.hash("p@ss wörd", salt: "a"))
    }

    func testSaltIsTruncatedTo16Characters() {
        XCTAssertEqual("$6$longsaltlongsalt$2gBGccY2AMNYVwH6xREKcc68gTMV8Yqt3lWXIBVKUWYN63jFJW08qhsWDgbHldi1veUuZMLczCBrUmjbosEN20",
                       SHA512Crypt.hash("p@ss wörd", salt: "longsaltlongsaltlongsalt"))
    }

    func testHashShapeForEmptyPassword() {
        let hash = SHA512Crypt.hash("", salt: "abc")
        let parts = hash.split(separator: "$", omittingEmptySubsequences: false)

        XCTAssertEqual(["", "6", "abc"], parts.prefix(3).map(String.init))
        XCTAssertEqual(86, parts[3].count)
        XCTAssertTrue(parts[3].allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "/" })
        XCTAssertEqual(hash, SHA512Crypt.hash("", salt: "abc"))
        XCTAssertNotEqual(hash, SHA512Crypt.hash("", salt: "abd"))
    }
}
