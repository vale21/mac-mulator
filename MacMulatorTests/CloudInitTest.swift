//
//  CloudInitTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class CloudInitTest: XCTestCase {
    private let sectorSize = 2048
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CloudInitTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testISOImageHasPrimaryAndJolietDescriptors() throws {
        let url = root.appendingPathComponent("test.iso")
        try ISO9660Image.write(volumeIdentifier: "cidata", files: [("user-data", Data("hello".utf8))], to: url)
        let image = try Data(contentsOf: url)

        XCTAssertEqual(0, image.count % sectorSize)
        XCTAssertEqual(26 * sectorSize, image.count)
        let primary = descriptor(image, sector: 16)
        XCTAssertEqual(1, primary[0])
        XCTAssertEqual("CD001", String(decoding: primary[1 ..< 6], as: UTF8.self))
        XCTAssertEqual("cidata", String(decoding: primary[40 ..< 72], as: UTF8.self).trimmingCharacters(in: .whitespaces))
        XCTAssertEqual(26, uint32(primary, 80))
        let joliet = descriptor(image, sector: 17)
        XCTAssertEqual(2, joliet[0])
        XCTAssertEqual([0x25, 0x2F, 0x45], Array(joliet[88 ..< 91]))
        XCTAssertEqual("cidata", ucs2(joliet.subdata(in: 40 ..< 72)))
        XCTAssertEqual(255, descriptor(image, sector: 18)[0])
    }

    func testISOImageFilesAreReadableThroughBothDirectories() throws {
        let url = root.appendingPathComponent("test.iso")
        let large = Data((0 ..< 5000).map { UInt8($0 % 251) })
        try ISO9660Image.write(volumeIdentifier: "cidata",
                               files: [("user-data", Data("user".utf8)), ("meta-data", Data("meta".utf8)), ("big.file.bin", large), ("empty", Data())],
                               to: url)
        let image = try Data(contentsOf: url)

        let jolietFiles = files(image, joliet: true)
        XCTAssertEqual(Set(["user-data", "meta-data", "big.file.bin", "empty"]), Set(jolietFiles.keys))
        XCTAssertEqual(Data("user".utf8), jolietFiles["user-data"])
        XCTAssertEqual(Data("meta".utf8), jolietFiles["meta-data"])
        XCTAssertEqual(large, jolietFiles["big.file.bin"])
        XCTAssertEqual(Data(), jolietFiles["empty"])

        let primaryFiles = files(image, joliet: false)
        XCTAssertEqual(Set(["USER_DAT.;1", "META_DAT.;1", "BIG.FIL;1", "EMPTY.;1"]), Set(primaryFiles.keys))
        XCTAssertEqual(large, primaryFiles["BIG.FIL;1"])
    }

    func testCloudInitVolumeIsRemovedForUnsupportedVMs() throws {
        let vm = makeLinuxVM()
        vm.os = QemuConstants.OS_WIN
        try Data("stale".utf8).write(to: URL(fileURLWithPath: CloudInitVolume.path(for: vm)))

        XCTAssertNil(try CloudInitVolume.update(for: vm))
        XCTAssertFalse(FileManager.default.fileExists(atPath: CloudInitVolume.path(for: vm)))
    }

    func testCloudInitVolumeIsRemovedWithoutProvisioningInformation() throws {
        let vm = makeLinuxVM()
        vm.provisioningInformation = nil
        try Data("stale".utf8).write(to: URL(fileURLWithPath: CloudInitVolume.path(for: vm)))

        XCTAssertNil(try CloudInitVolume.update(for: vm))
        XCTAssertFalse(FileManager.default.fileExists(atPath: CloudInitVolume.path(for: vm)))
    }

    func testCloudInitVolumeWithDefaultNetwork() throws {
        let vm = makeLinuxVM()
        vm.displayName = "--My Ubuntu -- Server!"

        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let files = try files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true).mapValues { String(decoding: $0, as: UTF8.self) }

        XCTAssertEqual(Set(["meta-data", "user-data", "network-config"]), Set(files.keys))
        let metaData = try XCTUnwrap(files["meta-data"])
        XCTAssertTrue(metaData.hasPrefix("instance-id: \"iid-macmulator-"))
        XCTAssertTrue(metaData.contains("local-hostname: \"my-ubuntu-server\"\n"))

        let userData = try XCTUnwrap(files["user-data"])
        XCTAssertTrue(userData.hasPrefix("#cloud-config\n"))
        XCTAssertTrue(userData.contains("  - name: \"vale\"\n"))
        XCTAssertTrue(userData.contains("    gecos: \"Vale \\\"The\\\" Tester\"\n"))
        XCTAssertTrue(userData.contains("    hashed_passwd: \"$6$abcdef0123456789$"))
        XCTAssertTrue(userData.contains("    ssh_authorized_keys:\n      - \"ssh-ed25519 AAAA key@host\"\n"))
        XCTAssertTrue(userData.contains(vm.id))
        XCTAssertFalse(userData.contains("package_upgrade"))

        XCTAssertEqual("""
        version: 2
        ethernets:
          net0:
            match:
              macaddress: "52:54:00:ab:cd:ef"
            dhcp4: true
            dhcp-identifier: mac

        """, files["network-config"])
    }

    func testCloudInitVolumeWithStaticNetwork() throws {
        let vm = makeLinuxVM(ipConfiguration: CloudInitIPConfiguration(ipv4Mode: .staticAddress, ipv4Cidr: "192.168.1.10/24", ipv4Gateway: "192.168.1.1",
                                                                       ipv6Mode: .staticAddress, ipv6Cidr: "fd00::10/64", ipv6Gateway: "fd00::1"),
                             upgradePackages: true)

        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let files = try files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true).mapValues { String(decoding: $0, as: UTF8.self) }

        XCTAssertTrue(try XCTUnwrap(files["user-data"]).contains("package_update: true\npackage_upgrade: true\n"))
        XCTAssertEqual("""
        version: 2
        ethernets:
          net0:
            match:
              macaddress: "52:54:00:ab:cd:ef"
            dhcp4: false
            dhcp6: false
            addresses:
              - "192.168.1.10/24"
              - "fd00::10/64"
            routes:
              - to: "0.0.0.0/0"
                via: "192.168.1.1"
              - to: "::/0"
                via: "fd00::1"
            nameservers:
              addresses:
                - "1.1.1.1"
              search:
                - "example.com"

        """, files["network-config"])
    }

    func testCloudInitVolumeWithDhcpAndDisabledIPv6() throws {
        let vm = makeLinuxVM(ipConfiguration: CloudInitIPConfiguration(ipv4Mode: .dhcp, ipv6Mode: .disabled), dnsServers: [], dnsDomains: [])

        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let networkConfig = try String(decoding: XCTUnwrap(files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true)["network-config"]), as: UTF8.self)

        XCTAssertTrue(networkConfig.contains("    dhcp4: true\n    dhcp6: false\n    dhcp-identifier: mac\n    accept-ra: false\n    link-local: []\n"))
        XCTAssertFalse(networkConfig.contains("addresses"))
        XCTAssertFalse(networkConfig.contains("nameservers"))
    }

    func testCloudInitVolumeWithSlaac() throws {
        let vm = makeLinuxVM(ipConfiguration: CloudInitIPConfiguration(ipv4Mode: .staticAddress, ipv4Cidr: "10.0.0.2/8", ipv4Gateway: "", ipv6Mode: .slaac))

        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let networkConfig = try String(decoding: XCTUnwrap(files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true)["network-config"]), as: UTF8.self)

        XCTAssertTrue(networkConfig.contains("    accept-ra: true\n"))
        XCTAssertFalse(networkConfig.contains("dhcp-identifier"))
        XCTAssertTrue(networkConfig.contains("    addresses:\n      - \"10.0.0.2/8\"\n"))
        XCTAssertFalse(networkConfig.contains("routes"))
    }

    func testCloudInitInstanceIdChangesOnlyWithTheConfiguration() throws {
        let vm = makeLinuxVM()

        let first = try instanceId(vm)
        XCTAssertEqual(first, try instanceId(vm))
        vm.displayName = "Another name"
        XCTAssertNotEqual(first, try instanceId(vm))
    }

    func testCloudInitHostNameFallsBackForNamesWithoutValidCharacters() throws {
        let vm = makeLinuxVM()
        vm.displayName = "!!! ---"

        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let metaData = try String(decoding: XCTUnwrap(files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true)["meta-data"]), as: UTF8.self)

        XCTAssertTrue(metaData.contains("local-hostname: \"macmulator-vm\"\n"))
    }

    func testCloudInitAssignsAndPersistsAMACAddress() throws {
        let vm = makeLinuxVM()
        vm.macAddress = nil

        XCTAssertNotNil(try CloudInitVolume.update(for: vm))
        let macAddress = try XCTUnwrap(vm.macAddress)
        XCTAssertEqual(6, macAddress.split(separator: ":").count)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/" + MacMulatorConstants.INFO_PLIST))
    }

    func testValidUserNames() {
        XCTAssertTrue(CloudInitValidator.isValidUserName("vale"))
        XCTAssertTrue(CloudInitValidator.isValidUserName("_svc-user_1"))
        XCTAssertFalse(CloudInitValidator.isValidUserName("Vale"))
        XCTAssertFalse(CloudInitValidator.isValidUserName("1vale"))
        XCTAssertFalse(CloudInitValidator.isValidUserName(""))
        XCTAssertFalse(CloudInitValidator.isValidUserName("a" + String(repeating: "b", count: 32)))
    }

    func testValidDomains() {
        XCTAssertTrue(CloudInitValidator.isValidDomain("example.com"))
        XCTAssertTrue(CloudInitValidator.isValidDomain("a-b.c1.local"))
        XCTAssertFalse(CloudInitValidator.isValidDomain("-example.com"))
        XCTAssertFalse(CloudInitValidator.isValidDomain("example..com"))
        XCTAssertFalse(CloudInitValidator.isValidDomain(String(repeating: "a", count: 64) + ".com"))
        XCTAssertFalse(CloudInitValidator.isValidDomain(Array(repeating: "abcdefghi", count: 26).joined(separator: ".")))
    }

    func testValidCidrs() {
        XCTAssertTrue(CloudInitValidator.isValidCidr("192.168.1.10/24", ipv6: false))
        XCTAssertTrue(CloudInitValidator.isValidCidr("10.0.0.1/32", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.1/0", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.1/33", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.1/024", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.1", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.256/24", ipv6: false))
        XCTAssertFalse(CloudInitValidator.isValidCidr("fd00::1/64", ipv6: false))
        XCTAssertTrue(CloudInitValidator.isValidCidr("fd00::1/64", ipv6: true))
        XCTAssertTrue(CloudInitValidator.isValidCidr("fd00::1/128", ipv6: true))
        XCTAssertFalse(CloudInitValidator.isValidCidr("fd00::1/129", ipv6: true))
        XCTAssertFalse(CloudInitValidator.isValidCidr("10.0.0.1/24", ipv6: true))
    }

    func testParseDnsDomainsAndServers() throws {
        XCTAssertEqual(["example.com", "lan"], try CloudInitValidator.parseDnsDomains(" example.com,\n lan ,, "))
        XCTAssertEqual([], try CloudInitValidator.parseDnsDomains("  "))
        XCTAssertEqual(["1.1.1.1", "2606:4700::1111"], try CloudInitValidator.parseDnsServers("1.1.1.1, 2606:4700::1111"))

        XCTAssertThrowsError(try CloudInitValidator.parseDnsDomains("example.com bad_domain")) { error in
            XCTAssertEqual("EditVMViewControllerCloudInit.dnsDomainInvalid", (error as? CloudInitValidationError)?.messageKey)
            XCTAssertEqual("bad_domain", (error as? CloudInitValidationError)?.argument as? String)
        }
        XCTAssertThrowsError(try CloudInitValidator.parseDnsServers("1.1.1.1 1.1.1")) { error in
            XCTAssertEqual("EditVMViewControllerCloudInit.dnsServerInvalid", (error as? CloudInitValidationError)?.messageKey)
        }
    }

    func testParseSshKeys() throws {
        let keys = try CloudInitValidator.parseSshKeys("""
        # a comment

          ssh-ed25519 AAAAC3NzaC1lZDI1NTE5 user@host
        ssh-rsa AAAAB3NzaC1yc2E=
        """)
        XCTAssertEqual(["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5 user@host", "ssh-rsa AAAAB3NzaC1yc2E="], keys)

        XCTAssertThrowsError(try CloudInitValidator.parseSshKeys("ssh-rsa AAAAB3NzaC1yc2E=\n\nssh-foo AAAA")) { error in
            XCTAssertEqual("EditVMViewControllerCloudInit.sshKeyInvalid", (error as? CloudInitValidationError)?.messageKey)
            XCTAssertEqual(3, (error as? CloudInitValidationError)?.argument as? Int)
        }
        XCTAssertThrowsError(try CloudInitValidator.parseSshKeys("ssh-rsa not*base64"))
        XCTAssertThrowsError(try CloudInitValidator.parseSshKeys("ssh-rsa"))
    }

    func testBuildIPConfiguration() throws {
        let config = try CloudInitValidator.buildIPConfiguration(ipv4Mode: .staticAddress, ipv4Cidr: " 10.0.0.2/24 ", ipv4Gateway: " 10.0.0.1 ",
                                                                 ipv6Mode: .dhcp, ipv6Cidr: "ignored", ipv6Gateway: "ignored")
        XCTAssertEqual(CloudInitIPConfiguration(ipv4Mode: .staticAddress, ipv4Cidr: "10.0.0.2/24", ipv4Gateway: "10.0.0.1", ipv6Mode: .dhcp), config)

        let dhcp = try CloudInitValidator.buildIPConfiguration(ipv4Mode: .dhcp, ipv4Cidr: "junk", ipv4Gateway: "junk", ipv6Mode: .disabled, ipv6Cidr: "", ipv6Gateway: "")
        XCTAssertEqual(CloudInitIPConfiguration(ipv4Mode: .dhcp, ipv6Mode: .disabled), dhcp)
    }

    func testBuildIPConfigurationErrors() {
        assertIPConfigurationError("ipv4CidrMissing", ipv4Cidr: " ")
        assertIPConfigurationError("ipv4CidrInvalid", ipv4Cidr: "10.0.0.2")
        assertIPConfigurationError("ipv4GatewayInvalid", ipv4Gateway: "10.0.0")
        assertIPConfigurationError("ipv6CidrMissing", ipv6Cidr: "")
        assertIPConfigurationError("ipv6CidrInvalid", ipv6Cidr: "fd00::1")
        assertIPConfigurationError("ipv6GatewayInvalid", ipv6Gateway: "10.0.0.1")
    }

    func testProvisioningInformationDecodesLegacyPlists() throws {
        let legacy: [String: Any] = ["userFullName": "Vale", "userName": "vale", "automaticLogin": true, "enableSSh": false, "passwordKeychainId": "id"]
        let data = try PropertyListSerialization.data(fromPropertyList: legacy, format: .xml, options: 0)

        let info = try PropertyListDecoder().decode(ProvisioningInformation.self, from: data)

        XCTAssertEqual("vale", info.userName)
        XCTAssertTrue(info.automaticLogin)
        XCTAssertEqual([], info.dnsDomains)
        XCTAssertEqual([], info.dnsServers)
        XCTAssertEqual([], info.sshKeys)
        XCTAssertFalse(info.upgradePackages)
        XCTAssertNil(info.ipConfiguration)
        XCTAssertEqual(info, try PropertyListDecoder().decode(ProvisioningInformation.self, from: PropertyListEncoder().encode(info)))
    }

    private func assertIPConfigurationError(_ key: String, ipv4Cidr: String = "10.0.0.2/24", ipv4Gateway: String = "", ipv6Cidr: String = "fd00::2/64", ipv6Gateway: String = "",
                                            file: StaticString = #filePath, line: UInt = #line)
    {
        XCTAssertThrowsError(try CloudInitValidator.buildIPConfiguration(ipv4Mode: .staticAddress, ipv4Cidr: ipv4Cidr, ipv4Gateway: ipv4Gateway,
                                                                         ipv6Mode: .staticAddress, ipv6Cidr: ipv6Cidr, ipv6Gateway: ipv6Gateway), file: file, line: line)
        { error in
            XCTAssertEqual("EditVMViewControllerCloudInit." + key, (error as? CloudInitValidationError)?.messageKey, file: file, line: line)
        }
    }

    /// Provisioning information decoded rather than created, so that the tests never touch the keychain
    private func makeLinuxVM(ipConfiguration: CloudInitIPConfiguration? = nil, upgradePackages: Bool = false,
                             dnsServers: [String] = ["1.1.1.1"], dnsDomains: [String] = ["example.com"]) -> VirtualMachine
    {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_UBUNTU)
        vm.path = root.path
        vm.displayName = "Ubuntu"
        vm.macAddress = "52:54:00:AB:CD:EF"
        var fields: [String: Any] = ["userFullName": "Vale \"The\" Tester", "userName": "vale", "automaticLogin": false, "enableSSh": true,
                                     "passwordKeychainId": "abcdef01-2345-6789-abcd-ef0123456789-" + UUID().uuidString,
                                     "dnsDomains": dnsDomains, "dnsServers": dnsServers, "sshKeys": ["ssh-ed25519 AAAA key@host"], "upgradePackages": upgradePackages]
        if let ipConfiguration, let encoded = try? PropertyListSerialization.propertyList(from: PropertyListEncoder().encode(ipConfiguration), format: nil) {
            fields["ipConfiguration"] = encoded
        }
        let data = try? PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
        vm.provisioningInformation = data.flatMap { try? PropertyListDecoder().decode(ProvisioningInformation.self, from: $0) }
        return vm
    }

    private func instanceId(_ vm: VirtualMachine) throws -> String {
        let path = try XCTUnwrap(CloudInitVolume.update(for: vm))
        let metaData = try String(decoding: XCTUnwrap(files(Data(contentsOf: URL(fileURLWithPath: path)), joliet: true)["meta-data"]), as: UTF8.self)
        return try XCTUnwrap(metaData.split(separator: "\n").first.map(String.init))
    }

    private func descriptor(_ image: Data, sector: Int) -> Data {
        image.subdata(in: sector * sectorSize ..< (sector + 1) * sectorSize)
    }

    private func uint32(_ data: Data, _ offset: Int) -> Int {
        (0 ..< 4).reduce(0) { $0 | Int(data[data.startIndex + offset + $1]) << (8 * $1) }
    }

    /// Joliet text: UCS-2 big endian, padded with spaces
    private func ucs2(_ data: Data) -> String {
        let units = stride(from: data.startIndex, to: data.endIndex - 1, by: 2).map { UInt16(data[$0]) << 8 | UInt16(data[$0 + 1]) }
        return String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespaces)
    }

    /// The files of the root directory of an ISO image, read through the primary or the Joliet volume descriptor
    private func files(_ image: Data, joliet: Bool) -> [String: Data] {
        let rootRecord = descriptor(image, sector: joliet ? 17 : 16).subdata(in: 156 ..< 190)
        let directoryStart = uint32(rootRecord, 2) * sectorSize
        let directory = image.subdata(in: directoryStart ..< directoryStart + uint32(rootRecord, 10))

        var result: [String: Data] = [:]
        var offset = 0
        while offset < directory.count, directory[offset] != 0 {
            let record = directory.subdata(in: offset ..< offset + Int(directory[offset]))
            offset += record.count
            let nameBytes = record.subdata(in: 33 ..< 33 + Int(record[32]))
            guard nameBytes != Data([0]), nameBytes != Data([1]) else { continue }

            let name = joliet ? ucs2(nameBytes) : String(decoding: nameBytes, as: UTF8.self)
            let start = uint32(record, 2) * sectorSize
            result[name] = image.subdata(in: start ..< start + uint32(record, 10))
        }
        return result
    }
}
