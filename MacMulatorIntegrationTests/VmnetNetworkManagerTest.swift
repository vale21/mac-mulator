//
//  VmnetNetworkManagerTest.swift
//  MacMulatorIntegrationTests
//

@testable import MacMulator
import vmnet
import XCTest

final class VmnetNetworkManagerTest: XCTestCase {
    private var root: URL!
    private var savedNetworks: Data?
    private var acquired: [(manager: AnyObject, vm: VirtualMachine)] = []

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: "/tmp").appendingPathComponent("vmnet-" + String(UUID().uuidString.prefix(8)))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        savedNetworks = UserDefaults.standard.data(forKey: MacMulatorConstants.PREFERENCE_KEY_VMNET_NETWORKS)
    }

    override func tearDownWithError() throws {
        if #available(macOS 26.0, *) {
            for (manager, vm) in acquired {
                (manager as? VmnetNetworkManager)?.releaseNetwork(for: vm)
            }
        }
        UserDefaults.standard.set(savedNetworks, forKey: MacMulatorConstants.PREFERENCE_KEY_VMNET_NETWORKS)
        try? FileManager.default.removeItem(at: root)
    }

    func testErrorMessages() {
        XCTAssertEqual("VMNET_NOT_AUTHORIZED", VmnetNetworkError.statusName(.VMNET_NOT_AUTHORIZED))
        XCTAssertEqual("VMNET_SHARING_SERVICE_BUSY", VmnetNetworkError.statusName(.VMNET_SHARING_SERVICE_BUSY))
        XCTAssertEqual("vmnet_return_t", VmnetNetworkError.statusName(.VMNET_SUCCESS))
        XCTAssertEqual(String(format: NSLocalizedString("VmnetNetworkManager.creationFailed", comment: ""), "Lab", "VMNET_FAILURE", Int(vmnet_return_t.VMNET_FAILURE.rawValue)),
                       VmnetNetworkError(networkName: "Lab", status: .VMNET_FAILURE).errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VmnetNetworkManager.subnetConflict", comment: ""), "Lab", "10.0.0.0/24", "en0", "10.0.0.0/16"),
                       VmnetSubnetConflictError(networkName: "Lab", subnet: "10.0.0.0/24", interface: "en0", interfaceSubnet: "10.0.0.0/16").errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VmnetNetworkManager.reservationCapacityExceeded", comment: ""), "Lab", 300, 253),
                       VmnetReservationCapacityError(networkName: "Lab", capacity: 253, required: 300).errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VmnetNetworkManager.invalidPortMapping", comment: ""), "Debian", "SSH", 70000),
                       VmnetInvalidPortMappingError(virtualMachineName: "Debian", mappingName: "SSH", port: 70000).errorDescription)
        XCTAssertFalse(VmnetUnsupportedError(virtualMachineName: "Debian").errorDescription?.isEmpty ?? true)
        XCTAssertFalse(QemuNetworkModeUnsupportedError(virtualMachineName: "Debian").errorDescription?.isEmpty ?? true)
    }

    func testVMsOnTheSameNetworkShareIt() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let network = try saveNetwork(mode: .hostOnly)
        let manager = VmnetNetworkManager()
        let first = makeVM(on: network)
        let second = makeVM(on: network)

        try acquire(manager, first)
        try acquire(manager, second)

        let shared = try XCTUnwrap(manager.network(for: first))
        XCTAssertTrue(shared == manager.network(for: second))
        XCTAssertEqual([first.id, second.id], manager.runningVirtualMachineIds(on: network))
        XCTAssertEqual([VmnetNetwork.parseSubnet(network.subnet)!.address + 1], manager.gatewayAddresses())

        manager.releaseNetwork(for: first)
        XCTAssertNil(manager.network(for: first))
        XCTAssertTrue(shared == manager.network(for: second))

        manager.releaseNetwork(for: second)
        XCTAssertTrue(manager.runningVirtualMachineIds(on: network).isEmpty)
        XCTAssertTrue(manager.gatewayAddresses().isEmpty)
    }

    func testIsolatedVMsGetTheirOwnSubnet() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let network = try XCTUnwrap(VmnetNetwork.network(withId: VmnetNetwork.ISOLATED_ID))
        let manager = VmnetNetworkManager()
        let first = makeVM(on: network)
        let second = makeVM(on: network)

        try acquire(manager, first)
        try acquire(manager, second)

        XCTAssertFalse(try XCTUnwrap(manager.network(for: first)) == manager.network(for: second))
        let gateways = manager.gatewayAddresses()
        XCTAssertEqual(2, gateways.count)
        for gateway in gateways {
            let address = String(cString: inet_ntoa(in_addr(s_addr: gateway.bigEndian)))
            XCTAssertTrue(VmnetNetwork.subnetsOverlap(address + "/32", MacMulatorConstants.VMNET_ISOLATED_SUBNETS_RANGE), address)
        }
        XCTAssertEqual([first.id, second.id], manager.runningVirtualMachineIds(on: network))

        // The subnet of a released VM is given to the next one
        manager.releaseNetwork(for: first)
        let third = makeVM(on: network)
        try acquire(manager, third)
        XCTAssertEqual(gateways, manager.gatewayAddresses())
    }

    func testIsolationBetweenVMsGoesThroughAForwarder() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let isolating = try saveNetwork(mode: .hostOnly, vmIsolation: true)
        let manager = VmnetNetworkManager()
        let vm = makeVM(on: isolating)

        try acquire(manager, vm)

        XCTAssertNotNil(manager.isolatedFileHandle(for: vm))
        manager.releaseNetwork(for: vm)
        XCTAssertNil(manager.isolatedFileHandle(for: vm))
    }

    func testAppleVMsWithoutIsolationAttachDirectly() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let network = try saveNetwork(mode: .hostOnly)
        let manager = VmnetNetworkManager()
        let vm = makeVM(on: network)

        try acquire(manager, vm)

        XCTAssertNil(manager.isolatedFileHandle(for: vm))
        XCTAssertNotNil(manager.network(for: vm))
    }

    func testQemuVMsGoThroughTheirSockets() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let network = try saveNetwork(mode: .hostOnly)
        let manager = VmnetNetworkManager()
        let vm = makeVM(on: network, type: MacMulatorConstants.QEMU_VM)

        try acquire(manager, vm)

        let sockets = QemuUtils.networkSocketPaths(forVMAt: vm.path)
        var status = stat()
        XCTAssertEqual(0, stat(sockets.macMulator, &status))
        XCTAssertEqual(S_IFSOCK, status.st_mode & S_IFMT)
        XCTAssertNotNil(manager.network(for: vm))
    }

    func testSubnetUsedByTheMacIsRefused() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        guard let hostSubnet = Utils.hostInterfaceSubnets().first(where: { !$0.subnet.hasPrefix("127.") }) else { throw XCTSkip("The Mac has no network interface") }
        let network = try saveNetwork(mode: .hostOnly, subnet: hostSubnet.subnet)
        let manager = VmnetNetworkManager()
        let vm = makeVM(on: network)

        XCTAssertThrowsError(try manager.acquireNetwork(for: vm)) { error in
            let conflict = error as? VmnetSubnetConflictError
            XCTAssertEqual(network.name, conflict?.networkName)
            XCTAssertNotNil(conflict?.interface)
        }
        XCTAssertNil(manager.network(for: vm))
        XCTAssertTrue(manager.gatewayAddresses().isEmpty)
    }

    func testVMWithoutPortForwardingIsNotBlocked() throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("vmnet networks need macOS 26") }
        let network = try saveNetwork(mode: .hostOnly)
        let manager = VmnetNetworkManager()
        let vm = makeVM(on: network)

        try acquire(manager, vm)

        XCTAssertNil(manager.virtualMachinesBlockingPortMappings(of: vm))
    }

    @available(macOS 26.0, *)
    private func acquire(_ manager: VmnetNetworkManager, _ vm: VirtualMachine) throws {
        do {
            try manager.acquireNetwork(for: vm)
            acquired.append((manager, vm))
        } catch let error as VmnetNetworkError {
            throw XCTSkip("vmnet networks cannot be created here: " + VmnetNetworkError.statusName(error.status))
        } catch let error as VmnetSubnetConflictError {
            throw XCTSkip("The test subnet is in use: " + error.subnet)
        }
    }

    private func makeVM(on network: VmnetNetwork, type: String = MacMulatorConstants.APPLE_VM) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: type)
        vm.vmnetNetworkId = network.id
        vm.macAddress = String(format: "52:54:00:%02x:%02x:%02x", Int.random(in: 0 ... 255), Int.random(in: 0 ... 255), Int.random(in: 0 ... 255))
        vm.path = root.appendingPathComponent(String(UUID().uuidString.prefix(8))).path
        try? FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        return vm
    }

    /// A custom network on a subnet the Mac does not use
    private func saveNetwork(mode: VmnetNetwork.Mode, vmIsolation: Bool = false, subnet: String? = nil) throws -> VmnetNetwork {
        let candidates = (0 ..< 50).map { _ in "10.\(Int.random(in: 100 ... 250)).\(Int.random(in: 0 ... 255)).0/24" }
        let hostSubnets = Utils.hostInterfaceSubnets().map(\.subnet)
        guard let free = subnet ?? candidates.first(where: { candidate in !hostSubnets.contains { VmnetNetwork.subnetsOverlap(candidate, $0) } }) else {
            throw XCTSkip("No free subnet")
        }
        let network = VmnetNetwork(name: "Test " + free, mode: mode, subnet: free, dhcpEnabled: true, natEnabled: false, vmIsolationEnabled: vmIsolation)
        VmnetNetwork.saveUserNetworks(VmnetNetwork.loadUserNetworks() + [network])
        return network
    }
}
