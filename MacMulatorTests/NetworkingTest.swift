//
//  NetworkingTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class NetworkingTest: XCTestCase {
    func testValidSubnets() {
        XCTAssertTrue(VmnetNetwork.isValidSubnet("192.168.1.0/24"))
        XCTAssertTrue(VmnetNetwork.isValidSubnet("10.0.0.0/8"))
        XCTAssertTrue(VmnetNetwork.isValidSubnet("172.16.0.4/30"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet("192.168.1.1/24"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet("10.0.0.0/7"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet("10.0.0.0/31"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet("10.0.0.0"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet("fd00::/64"))
        XCTAssertFalse(VmnetNetwork.isValidSubnet(""))
    }

    func testSubnetsOverlap() {
        XCTAssertTrue(VmnetNetwork.subnetsOverlap("10.0.0.0/8", "10.1.0.0/16"))
        XCTAssertTrue(VmnetNetwork.subnetsOverlap("10.1.0.0/16", "10.0.0.0/8"))
        XCTAssertTrue(VmnetNetwork.subnetsOverlap("192.168.1.0/24", "192.168.1.0/24"))
        XCTAssertTrue(VmnetNetwork.subnetsOverlap(MacMulatorConstants.VMNET_ISOLATED_SUBNETS_RANGE, "192.168.200.0/24"))
        XCTAssertFalse(VmnetNetwork.subnetsOverlap("192.168.1.0/24", "192.168.2.0/24"))
        XCTAssertFalse(VmnetNetwork.subnetsOverlap(MacMulatorConstants.VMNET_SHARED_SUBNET, MacMulatorConstants.VMNET_HOST_ONLY_SUBNET))
        XCTAssertFalse(VmnetNetwork.subnetsOverlap("not a subnet", "10.0.0.0/8"))
    }

    func testParseSubnetAndNetworkMask() throws {
        let parsed = try XCTUnwrap(VmnetNetwork.parseSubnet("192.168.129.7/24"))
        XCTAssertEqual(0xC0A8_8107, parsed.address)
        XCTAssertEqual(24, parsed.prefixLength)
        XCTAssertNil(VmnetNetwork.parseSubnet("192.168.129.7"))

        XCTAssertEqual(0, VmnetNetwork.networkMask(0))
        XCTAssertEqual(0xFF00_0000, VmnetNetwork.networkMask(8))
        XCTAssertEqual(0xFFFF_FF00, VmnetNetwork.networkMask(24))
        XCTAssertEqual(UInt32.max, VmnetNetwork.networkMask(32))
    }

    func testBuiltInNetworks() {
        let networks = VmnetNetwork.builtInNetworks()

        XCTAssertEqual([VmnetNetwork.SHARED_ID, VmnetNetwork.HOST_ONLY_ID, VmnetNetwork.ISOLATED_ID], networks.map(\.id))
        XCTAssertTrue(networks.allSatisfy(\.isBuiltIn))
        XCTAssertEqual([true, false, false], networks.map(\.supportsPortForwarding))
        XCTAssertEqual(MacMulatorConstants.VMNET_ISOLATED_SUBNETS_RANGE, networks[2].addressRange)
        XCTAssertEqual(MacMulatorConstants.VMNET_SHARED_SUBNET, networks[0].addressRange)
        XCTAssertTrue(networks.filter { $0.mode != .isolated }.allSatisfy { VmnetNetwork.isValidSubnet($0.subnet) })
    }

    func testCustomNetworkProperties() {
        let sharedWithoutNat = VmnetNetwork(name: "No NAT", mode: .shared, subnet: "10.10.0.0/16", dhcpEnabled: true, natEnabled: false)
        let isolated = VmnetNetwork(name: "Isolated", mode: .isolated, subnet: "10.20.0.0/16", dhcpEnabled: false, natEnabled: false, vmIsolationEnabled: true)

        XCTAssertFalse(sharedWithoutNat.isBuiltIn)
        XCTAssertFalse(sharedWithoutNat.supportsPortForwarding)
        XCTAssertFalse(sharedWithoutNat.isVMIsolationEnabled)
        XCTAssertTrue(isolated.isVMIsolationEnabled)
        XCTAssertEqual(MacMulatorConstants.VMNET_ISOLATED_SUBNETS_RANGE, isolated.addressRange)
    }

    func testEffectiveNetworkFallsBackToShared() {
        let custom = VmnetNetwork(id: "custom", name: "Custom", mode: .hostOnly, subnet: "10.10.0.0/16", dhcpEnabled: true, natEnabled: false)
        let networks = VmnetNetwork.builtInNetworks() + [custom]

        XCTAssertEqual("custom", VmnetNetwork.effectiveNetwork(withId: "custom", in: networks)?.id)
        XCTAssertEqual(VmnetNetwork.HOST_ONLY_ID, VmnetNetwork.effectiveNetwork(withId: VmnetNetwork.HOST_ONLY_ID, in: networks)?.id)
        XCTAssertEqual(VmnetNetwork.SHARED_ID, VmnetNetwork.effectiveNetwork(withId: nil, in: networks)?.id)
        XCTAssertEqual(VmnetNetwork.SHARED_ID, VmnetNetwork.effectiveNetwork(withId: "deleted", in: networks)?.id)
        XCTAssertNil(VmnetNetwork.effectiveNetwork(withId: "deleted", in: [custom]))
    }

    func testNetworksSavedBeforeVMIsolationAreDecoded() throws {
        let legacy: [[String: Any]] = [["id": "old", "name": "Old", "mode": "hostOnly", "subnet": "10.30.0.0/16", "dhcpEnabled": true, "natEnabled": false]]
        let data = try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)

        let networks = try PropertyListDecoder().decode([VmnetNetwork].self, from: data)

        XCTAssertEqual(1, networks.count)
        XCTAssertEqual(.hostOnly, networks[0].mode)
        XCTAssertNil(networks[0].vmIsolationEnabled)
        XCTAssertFalse(networks[0].isVMIsolationEnabled)
    }

    func testObservedAddressFromIPv4Packet() {
        let mac: [UInt8] = [0x52, 0x54, 0x00, 0x10, 0x00, 0x01]
        observe(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [192, 168, 64, 5], size: 34))

        XCTAssertEqual("192.168.64.5", ObservedGuestAddresses.address(for: "52:54:00:10:00:01"))
        XCTAssertEqual("192.168.64.5", ObservedGuestAddresses.address(for: "52:54:0:10:0:1"))

        observe(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [192, 168, 64, 6], size: 60))
        XCTAssertEqual("192.168.64.6", ObservedGuestAddresses.address(for: "52:54:00:10:00:01"))

        ObservedGuestAddresses.forget("52:54:00:10:00:01")
        XCTAssertNil(ObservedGuestAddresses.address(for: "52:54:00:10:00:01"))
    }

    func testObservedAddressFromARPMessage() {
        let mac: [UInt8] = [0x52, 0x54, 0x00, 0x10, 0x00, 0x02]
        observe(frame(source: mac, etherType: 0x0806, addressOffset: 28, address: [10, 0, 0, 9], size: 42))

        XCTAssertEqual("10.0.0.9", ObservedGuestAddresses.address(for: "52:54:00:10:00:02"))
        ObservedGuestAddresses.forget(UInt64(0x5254_0010_0002))
        XCTAssertNil(ObservedGuestAddresses.address(for: "52:54:00:10:00:02"))
    }

    func testObservedAddressesIgnoreIrrelevantFrames() {
        let mac: [UInt8] = [0x52, 0x54, 0x00, 0x10, 0x00, 0x03]
        let key = "52:54:00:10:00:03"

        observe(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [0, 0, 0, 0], size: 34))
        observe(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [169, 254, 1, 2], size: 34))
        observe(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [192, 168, 1, 2], size: 33))
        observe(frame(source: mac, etherType: 0x0806, addressOffset: 28, address: [192, 168, 1, 2], size: 41))
        observe(frame(source: mac, etherType: 0x86DD, addressOffset: 26, address: [192, 168, 1, 2], size: 80))
        observe(Array(frame(source: mac, etherType: 0x0800, addressOffset: 26, address: [192, 168, 1, 2], size: 34).prefix(13)))

        XCTAssertNil(ObservedGuestAddresses.address(for: key))
    }

    func testObservedAddressesRejectInvalidMACAddresses() {
        XCTAssertNil(ObservedGuestAddresses.address(for: "52:54:00:10:00"))
        XCTAssertNil(ObservedGuestAddresses.address(for: "not a mac"))
        ObservedGuestAddresses.forget("garbage")
    }

    func testQemuImgCommands() {
        let qemuPath = "/opt/my\\ qemu"
        let qemuImg = Utils.shellQuote("/opt/my qemu/" + QemuConstants.QEMU_IMG)

        XCTAssertEqual(qemuImg, QemuImgCommandBuilder(qemuPath: qemuPath).build())
        XCTAssertEqual(qemuImg + " create -f qcow2 -o size=64G " + Utils.shellQuote("/VMs/Bob's VM/disk.qcow2"),
                       QemuImgCommandBuilder(qemuPath: qemuPath).withCommand("create").withFormat("qcow2").withSize("64G").withName("/VMs/Bob's VM/disk.qcow2").build())
        XCTAssertEqual(qemuImg + " convert -f raw -O qcow2 " + Utils.shellQuote("/a.img") + " " + Utils.shellQuote("/b.qcow2"),
                       QemuImgCommandBuilder(qemuPath: qemuPath).withCommand("convert").withFormat("raw").withTargetFormat("qcow2").withName("/a.img").withTargetName("/b.qcow2").build())
        XCTAssertEqual(qemuImg + " create -f qcow2 -b " + Utils.shellQuote("/base.qcow2") + " -F qcow2 " + Utils.shellQuote("/overlay.qcow2"),
                       QemuImgCommandBuilder(qemuPath: qemuPath).withCommand("create").withFormat("qcow2").withBackingFile("/base.qcow2").withBackingFormat("qcow2").withName("/overlay.qcow2").build())
        XCTAssertEqual(qemuImg + " resize " + Utils.shellQuote("/d.qcow2") + " --shrink 10G",
                       QemuImgCommandBuilder(qemuPath: qemuPath).withCommand("resize").withName("/d.qcow2").withShrinkArg(true).withShortSize("10G").build())
        XCTAssertEqual(qemuImg + " resize " + Utils.shellQuote("/d.qcow2") + " 20G",
                       QemuImgCommandBuilder(qemuPath: qemuPath).withCommand("resize").withName("/d.qcow2").withShrinkArg(false).withShortSize("20G").build())
    }

    private func frame(source: [UInt8], etherType: UInt16, addressOffset: Int, address: [UInt8], size: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: max(size, addressOffset + 4))
        bytes.replaceSubrange(0 ..< 6, with: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
        bytes.replaceSubrange(6 ..< 12, with: source)
        bytes[12] = UInt8(etherType >> 8)
        bytes[13] = UInt8(etherType & 0xFF)
        bytes.replaceSubrange(addressOffset ..< addressOffset + 4, with: address)
        return Array(bytes.prefix(size))
    }

    private func observe(_ frame: [UInt8]) {
        frame.withUnsafeBytes { ObservedGuestAddresses.observe($0.baseAddress!, size: frame.count) }
    }
}
