//
//  QemuRunnerTest.swift
//  MacMulatorTests
//
//  Created by Vale on 05/12/26.
//

@testable import MacMulator
import XCTest

class QemuRunnerTest: XCTestCase {
    var rootDirectory: URL!
    var vmDirectory: URL!
    var qemuDirectory: URL!
    var qemuSettings: QemuSettings!

    override func setUpWithError() throws {
        rootDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("QemuRunnerTest-" + UUID().uuidString)
        // Shell characters in the VM folder must never leak into the command
        vmDirectory = rootDirectory.appendingPathComponent("Bob's VMs/$(touch pwned) `id` (test).qvm")
        qemuDirectory = rootDirectory.appendingPathComponent("Qemu folder")
        try FileManager.default.createDirectory(at: vmDirectory, withIntermediateDirectories: true)

        qemuSettings = QemuSettings(useBundledQemu: false, qemuPath: qemuDirectory.path)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: rootDirectory)
    }

    func testExecutableIsInTheConfiguredQemuFolder() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(qemuDirectory.path + "/" + QemuConstants.ARCH_X64, arguments.first)
    }

    func testEachArchitectureRunsItsOwnExecutable() throws {
        let architectures = [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM, QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64, QemuConstants.ARCH_68K]

        for architecture in architectures {
            let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: architecture)

            XCTAssertEqual(qemuDirectory.path + "/" + architecture, try arguments(for: vm).first, architecture)
        }
    }

    func testLinuxX86_64Hardware() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["q35"], values(of: "-M", in: arguments))
        XCTAssertEqual(["4096"], values(of: "-m", in: arguments))
        XCTAssertEqual(["cores=4,threads=1,sockets=1,maxcpus=4"], values(of: "-smp", in: arguments))
        XCTAssertEqual(["pc-bios"], values(of: "-L", in: arguments))
        XCTAssertEqual(["default,show-cursor=off"], values(of: "-display", in: arguments))
        XCTAssertEqual(["base=utc,clock=host"], values(of: "-rtc", in: arguments))
        XCTAssertTrue(arguments.contains("-usb"))
        XCTAssertTrue(values(of: "-accel", in: arguments).isEmpty)
        for device in ["virtio-gpu", "usb-kbd", "usb-tablet", "intel-hda", "hda-duplex"] {
            XCTAssertTrue(values(of: "-device", in: arguments).contains(device), device)
        }
    }

    func testLinuxX86_64HasASingleVideoCard() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        // Without -vga none Qemu adds a standard VGA card next to virtio-gpu, and the guest draws on that one
        XCTAssertEqual(["none"], try values(of: "-vga", in: arguments(for: vm)))
    }

    func testBIOSGuestsUseAVGACompatibleVideoCard() throws {
        let configurations = [
            (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_7),
            (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_10),
            (QemuConstants.OS_LINUX, QemuConstants.SUB_REACT_OS),
        ]

        for (os, subtype) in configurations {
            let vm = makeVirtualMachine(os: os, subtype: subtype, architecture: QemuConstants.ARCH_X64)
            // Like a VM whose configuration has no video device: the default of its subtype applies
            vm.videoDevice = nil

            let arguments = try arguments(for: vm)

            XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.VGA_VIRTIO), subtype)
            XCTAssertFalse(values(of: "-device", in: arguments).contains(QemuConstants.VGA_VIRTIO_GPU), subtype)
            XCTAssertEqual(["none"], values(of: "-vga", in: arguments), subtype)
        }
    }

    func testLinuxARM64Hardware() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["virt,highmem=on"], values(of: "-M", in: arguments))
        XCTAssertEqual(["default,show-cursor=on"], values(of: "-display", in: arguments))
        XCTAssertTrue(values(of: "-L", in: arguments).isEmpty)
        XCTAssertTrue(values(of: "-accel", in: arguments).isEmpty)
        XCTAssertTrue(values(of: "-device", in: arguments).contains("nec-usb-xhci,id=usb-bus"))
    }

    func testBootArgumentFollowsTheBootDrive() throws {
        let netBoot = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        XCTAssertEqual(["n"], try values(of: "-boot", in: arguments(for: netBoot)))

        let diskBoot = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        try addDrive(to: diskBoot, name: "disk-0.qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2, isBootDrive: true)
        XCTAssertEqual(["c"], try values(of: "-boot", in: arguments(for: diskBoot)))

        let cdBoot = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        try addDrive(to: cdBoot, name: "install.iso", mediaType: QemuConstants.MEDIATYPE_CDROM, format: QemuConstants.FORMAT_RAW, isBootDrive: true)
        XCTAssertEqual(["d"], try values(of: "-boot", in: arguments(for: cdBoot)))
    }

    func testDrivesAreIndexedAfterTheBootDrive() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let cdrom = try addDrive(to: vm, name: "install.iso", mediaType: QemuConstants.MEDIATYPE_CDROM, format: QemuConstants.FORMAT_RAW)
        let dataDisk = try addDrive(to: vm, name: "disk-1.qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2)
        let bootDisk = try addDrive(to: vm, name: "disk-0.qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2, isBootDrive: true)

        let drives = try values(of: "-drive", in: arguments(for: vm))

        XCTAssertEqual(3, drives.count)
        XCTAssertTrue(drives.contains("file=" + bootDisk.path + ",format=qcow2,index=0,media=disk"))
        XCTAssertTrue(drives.contains("file=" + dataDisk.path + ",format=qcow2,index=1,media=disk"))
        XCTAssertTrue(drives.contains("file=" + cdrom.path + ",format=raw,index=2,media=cdrom"))
    }

    func testDriveOfUnknownFormatHasNoFormatOption() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let disk = try addDrive(to: vm, name: "disk-0.img", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_UNKNOWN, isBootDrive: true)

        XCTAssertEqual(["file=" + disk.path + ",index=0,media=disk"], try values(of: "-drive", in: arguments(for: vm)))
    }

    func testNvmeDrive() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let nvme = try addDrive(to: vm, name: "nvme-1.qcow2", mediaType: QemuConstants.MEDIATYPE_NVME, format: QemuConstants.FORMAT_QCOW2)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["file=" + nvme.path + ",if=none,id=nvme_1,index=1,cache=writethrough"], values(of: "-drive", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("nvme,drive=nvme_1,serial=MACMULATOR_NVME_1"))
    }

    func testUsbDiskImage() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let usb = try addDrive(to: vm, name: "Bob's \"stick\" $(id).img", mediaType: QemuConstants.MEDIATYPE_USB, format: QemuConstants.FORMAT_RAW)

        let arguments = try arguments(for: vm)

        XCTAssertTrue(values(of: "-device", in: arguments).contains("usb-storage,id=" + QemuUtils.usbImageDeviceId(usb.path) + ",drive=drive1,removable=false"))
        XCTAssertEqual(["if=none,media=disk,id=drive1,file=" + usb.path + ",cache=writethrough"], values(of: "-drive", in: arguments))
    }

    func testUsbCdromImage() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let cdrom = try addDrive(to: vm, name: "tools; `id`.iso", mediaType: QemuConstants.MEDIATYPE_USB_CDROM, format: QemuConstants.FORMAT_RAW)

        let arguments = try arguments(for: vm)

        XCTAssertTrue(values(of: "-device", in: arguments).contains("usb-storage,id=" + QemuUtils.usbImageDeviceId(cdrom.path) + ",drive=drive1,removable=true,bootindex=1,bus=usb-bus.0"))
        XCTAssertEqual(["if=none,format=raw,media=cdrom,id=drive1,file.filename=" + cdrom.path + ",file.locking=off,readonly=on"], values(of: "-drive", in: arguments))
    }

    func testEfiFirmwareAndVariables() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)
        let efi = try addDrive(to: vm, name: "efi-0.fd", mediaType: QemuConstants.MEDIATYPE_EFI, format: QemuConstants.FORMAT_RAW)
        let efiVars = try addDrive(to: vm, name: "efi-vars-0.fd", mediaType: QemuConstants.MEDIATYPE_EFI_VARS, format: QemuConstants.FORMAT_RAW)

        let drives = try values(of: "-drive", in: arguments(for: vm))

        XCTAssertEqual(["if=pflash,format=raw,unit=0,file.filename=" + efi.path + ",file.locking=off", "if=pflash,format=raw,unit=1,file=" + efiVars.path], drives)
    }

    func testDrivePathsWithShellCharactersStayInOneArgument() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let disk = try addDrive(to: vm, name: "disk; rm -rf ~ | `id` & \"x\" 'y' \\z.qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2, isBootDrive: true)

        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()

        XCTAssertEqual(["file=" + disk.path + ",format=qcow2,index=0,media=disk"], try values(of: "-drive", in: XCTUnwrap(Shell.splitArguments(command))))
    }

    func testUserModeNetworkForwardsPortMappings() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.portMappings = [PortMapping(name: "SSH", vmPort: 22, hostPort: 2222), PortMapping(name: "HTTP", vmPort: 80, hostPort: 8080)]

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["user,id=network-0,hostfwd=tcp::2222-:22,hostfwd=tcp::8080-:80"], values(of: "-netdev", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.NETWORK_VMXNET3 + ",netdev=network-0"))
    }

    func testARM64VMHasOneNetworkCard() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(1, values(of: "-netdev", in: arguments).count)
        XCTAssertEqual(1, values(of: "-device", in: arguments).filter { $0.contains("netdev=") }.count)
        XCTAssertTrue(values(of: "-nic", in: arguments).isEmpty)
    }

    func testUserModeNetworkWithoutPortMappings() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.portMappings = []

        XCTAssertEqual(["user,id=network-0"], try values(of: "-netdev", in: arguments(for: vm)))
    }

    func testNetworkCardUsesTheConfiguredDeviceAndMacAddress() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.networkDevice = "virtio-net-pci"
        vm.macAddress = "52:54:00:12:34:56"

        XCTAssertTrue(try values(of: "-device", in: arguments(for: vm)).contains("virtio-net-pci,netdev=network-0,mac=52:54:00:12:34:56"))
    }

    func testDisabledNetworkRemovesEveryNetworkCard() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)
        vm.networkEnabled = false

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["none"], values(of: "-nic", in: arguments))
        XCTAssertTrue(values(of: "-netdev", in: arguments).isEmpty)
        XCTAssertFalse(values(of: "-device", in: arguments).contains { $0.contains("netdev=") })
    }

    func testLinuxGetsGuestAgentQmpAndSerialSockets() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["unix:" + QemuUtils.serialSocketPath(forVMAt: vm.path) + ",server=on,wait=off"], values(of: "-serial", in: arguments))
        XCTAssertEqual(["unix:" + QemuUtils.qmpSocketPath(forVMAt: vm.path) + ",server=on,wait=off"], values(of: "-qmp", in: arguments))
        XCTAssertEqual([
            "socket,id=qga0,path=" + QemuUtils.guestAgentSocketPath(forVMAt: vm.path) + ",server=on,wait=off",
            "socket,id=sensors0,path=" + QemuUtils.hostSensorsSocketPath(forVMAt: vm.path) + ",server=on,wait=off",
        ], values(of: "-chardev", in: arguments))
        XCTAssertEqual(1, values(of: "-device", in: arguments).filter { $0 == "virtio-serial-pci" }.count)
        XCTAssertTrue(values(of: "-device", in: arguments).contains("virtserialport,chardev=qga0,name=org.qemu.guest_agent.0"))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("virtserialport,chardev=sensors0,name=macmulator.sensors"))
    }

    func testLinuxHasNoSensorsPortWhenTheSharingIsOff() throws {
        UserDefaults.standard.set(false, forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS)
        defer { UserDefaults.standard.removeObject(forKey: MacMulatorConstants.PREFERENCE_KEY_SHARE_HOST_SENSORS) }
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["socket,id=qga0,path=" + QemuUtils.guestAgentSocketPath(forVMAt: vm.path) + ",server=on,wait=off"], values(of: "-chardev", in: arguments))
        XCTAssertFalse(values(of: "-device", in: arguments).contains { $0.contains("macmulator.sensors") })
    }

    func testIntelMacGuestGetsTheSensorsPortOnAnyNetwork() throws {
        for networkMode in [QemuConstants.NETWORK_MODE_USER, QemuConstants.NETWORK_MODE_VMNET, QemuConstants.NETWORK_MODE_BRIDGED] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SEQUOIA, architecture: QemuConstants.ARCH_X64)
            vm.networkMode = networkMode
            vm.macAddress = "52:54:00:12:34:56"

            let arguments = try arguments(for: vm)

            XCTAssertTrue(values(of: "-chardev", in: arguments).contains("socket,id=sensors0,path=" + QemuUtils.hostSensorsSocketPath(forVMAt: vm.path) + ",server=on,wait=off"), networkMode)
            XCTAssertTrue(values(of: "-device", in: arguments).contains("virtserialport,chardev=sensors0,name=macmulator.sensors"), networkMode)
            XCTAssertEqual(1, values(of: "-device", in: arguments).filter { $0 == "virtio-serial-pci" }.count, networkMode)
            XCTAssertTrue(Utils.isMacMulatorToolsSupported(vm), networkMode)
        }
    }

    func testWindowsGetsTheSensorsPort() throws {
        for architecture in [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: architecture)

            let arguments = try arguments(for: vm)

            XCTAssertTrue(values(of: "-chardev", in: arguments).contains("socket,id=sensors0,path=" + QemuUtils.hostSensorsSocketPath(forVMAt: vm.path) + ",server=on,wait=off"), architecture)
            XCTAssertTrue(values(of: "-device", in: arguments).contains("virtserialport,chardev=sensors0,name=macmulator.sensors"), architecture)
            XCTAssertEqual(1, values(of: "-device", in: arguments).filter { $0 == "virtio-serial-pci" }.count, architecture)
        }
    }

    func testSensorsPortNameFitsInTheDeviceNamesOfMacOS() {
        // devfs refuses longer names, and the port has no device in the guest
        XCTAssertLessThanOrEqual(("tty." + MacMulatorConstants.MACMULATOR_SENSORS_VIRTIO_PORT_NAME).utf8.count, 31)
    }

    func testIntelMacGuestsOlderThanMontereyHaveNoToolsNorSensors() throws {
        for subtype in [QemuConstants.SUB_MAC_CATALINA, QemuConstants.SUB_MAC_BIG_SUR] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: subtype, architecture: QemuConstants.ARCH_X64)
            XCTAssertFalse(try arguments(for: vm).contains { $0.contains("sensors0") }, subtype)
            XCTAssertFalse(Utils.isMacMulatorToolsSupported(vm), subtype)
            XCTAssertFalse(Utils.isHostSensorsSupported(vm), subtype)
        }

        let monterey = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)
        XCTAssertTrue(try values(of: "-device", in: arguments(for: monterey)).contains("virtserialport,chardev=sensors0,name=macmulator.sensors"))
        XCTAssertEqual(Utils.isUSBImageAttachSupported(monterey), Utils.isMacMulatorToolsSupported(monterey))
    }

    func testClassicMacGuestsHaveNoSensors() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_SYSTEM_7, architecture: QemuConstants.ARCH_68K)

        XCTAssertFalse(try arguments(for: vm).contains { $0.contains("sensors0") })
        XCTAssertFalse(Utils.isMacMulatorToolsSupported(vm))
    }

    func testWindows11UsesLocalTimeAndTpm() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["base=localtime,clock=host"], values(of: "-rtc", in: arguments))
        XCTAssertTrue(values(of: "-serial", in: arguments).isEmpty)
        XCTAssertTrue(values(of: "-chardev", in: arguments).contains("socket,id=chrtpm,path=" + QemuUtils.tpmSocketPath(forVMAt: vm.path)))
        XCTAssertEqual(["emulator,id=tpm0,chardev=chrtpm"], values(of: "-tpmdev", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("tpm-tis,tpmdev=tpm0"))
    }

    func testLinuxHasNoTpm() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        XCTAssertTrue(try values(of: "-tpmdev", in: arguments(for: vm)).isEmpty)
    }

    func testVirtFSSharedFolders() throws {
        let writable = try makeSharedFolder("Shared, Docs")
        let readOnly = try makeSharedFolder("Bob's $(stuff)")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: writable.path, readOnly: false), SharedFolder(path: readOnly.path, readOnly: true)]

        let arguments = try arguments(for: vm)

        XCTAssertEqual([
            "local,id=virtfs0,path=" + writable.path.replacingOccurrences(of: ",", with: ",,") + ",security_model=none",
            "local,id=virtfs1,path=" + readOnly.path + ",security_model=none,readonly=on",
        ], values(of: "-fsdev", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("virtio-9p-pci,fsdev=virtfs0,mount_tag=mm.Shared__Docs,addr=0x10"))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("virtio-9p-pci,fsdev=virtfs1,mount_tag=mm.Bob_s___stuff_,addr=0x11"))
    }

    func testAllSharedFoldersReadOnly() throws {
        let folder = try makeSharedFolder("Shared")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]
        vm.sharedFoldersReadOnly = true

        XCTAssertEqual(["local,id=virtfs0,path=" + folder.path + ",security_model=none,readonly=on"], try values(of: "-fsdev", in: arguments(for: vm)))
    }

    func testMissingSharedFoldersAreSkipped() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: rootDirectory.appendingPathComponent("missing").path, readOnly: false)]

        XCTAssertTrue(try values(of: "-fsdev", in: arguments(for: vm)).isEmpty)
    }

    func testWindowsHasNoVirtFS() throws {
        let folder = try makeSharedFolder("Shared")
        let vm = makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]

        XCTAssertTrue(try values(of: "-fsdev", in: arguments(for: vm)).isEmpty)
    }

    func testPowerPCMacUsesOpenFirmwareSettings() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_OS_9, architecture: QemuConstants.ARCH_PPC)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["mac99"], values(of: "-M", in: arguments))
        XCTAssertEqual(["1280x800x32"], values(of: "-g", in: arguments))
        XCTAssertEqual(["auto-boot?=true", "vga-ndrv?=true"], values(of: "-prom-env", in: arguments))
        XCTAssertEqual(["base=localtime,clock=host"], values(of: "-rtc", in: arguments))
    }

    func testM68kMacHasNoNetworkNorGuestAgent() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_SYSTEM_7, architecture: QemuConstants.ARCH_68K)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["q800"], values(of: "-M", in: arguments))
        XCTAssertTrue(values(of: "-netdev", in: arguments).isEmpty)
        XCTAssertTrue(values(of: "-chardev", in: arguments).isEmpty)
        XCTAssertEqual(["unix:" + QemuUtils.qmpSocketPath(forVMAt: vm.path) + ",server=on,wait=off"], values(of: "-qmp", in: arguments))
    }

    func testIntelMacGuest() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["menu=on"], values(of: "-boot", in: arguments))
        XCTAssertEqual(["tcg,thread=multi,tb-size=1024"], values(of: "-accel", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("isa-applesmc,osk=ourhardworkbythesewordsguardedpleasedontsteal(c)AppleComputerInc"))
        XCTAssertTrue(values(of: "-fsdev", in: arguments).isEmpty)
    }

    func testIntelMacGuestWithVirtualSMCHasNoQemuSMC() throws {
        for (subtype, hasQemuSMC) in [(QemuConstants.SUB_MAC_CATALINA, true), (QemuConstants.SUB_MAC_BIG_SUR, false), (QemuConstants.SUB_MAC_MONTEREY, false), (QemuConstants.SUB_MAC_SEQUOIA, false)] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: subtype, architecture: QemuConstants.ARCH_X64)

            let arguments = try arguments(for: vm)

            XCTAssertEqual(hasQemuSMC, values(of: "-device", in: arguments).contains { $0.hasPrefix("isa-applesmc") }, subtype)
        }
    }

    func testHeadlessVMHasNoDisplay() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.headless = true

        XCTAssertEqual(["none,show-cursor=off"], try values(of: "-display", in: arguments(for: vm)))
    }

    func testSpiceDisplayWhenQemuSupportsIt() throws {
        try makeFakeQemu(architecture: QemuConstants.ARCH_X64)
        let folder = try makeSharedFolder("Shared")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.enableSpiceDisplay = true
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["unix=on,addr=" + QemuUtils.spiceSocketPath(forVMAt: vm.path) + ",disable-ticketing=on"], values(of: "-spice", in: arguments))
        XCTAssertEqual(["none,show-cursor=off"], values(of: "-display", in: arguments))
        XCTAssertTrue(values(of: "-chardev", in: arguments).contains("spicevmc,id=spicechannel0,name=vdagent"))
        XCTAssertTrue(values(of: "-chardev", in: arguments).contains("spiceport,id=webdav0,name=org.spice-space.webdav.0"))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("virtserialport,chardev=webdav0,name=org.spice-space.webdav.0"))
        // Shared folders go through SPICE WebDAV, not 9p
        XCTAssertTrue(values(of: "-fsdev", in: arguments).isEmpty)
    }

    func testNoSpiceWhenDisabled() throws {
        try makeFakeQemu(architecture: QemuConstants.ARCH_X64)
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.enableSpiceDisplay = false

        let arguments = try arguments(for: vm)

        XCTAssertTrue(values(of: "-spice", in: arguments).isEmpty)
        XCTAssertEqual(["default,show-cursor=off"], values(of: "-display", in: arguments))
    }

    func testCustomCommandIsUsedAsIs() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuCommand = "'" + qemuDirectory.path + "/qemu-system-x86_64' -m 512"

        XCTAssertEqual(vm.qemuCommand, QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand())
    }

    func testGeneratedCommandsPassValidation() throws {
        let configurations = [
            (QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN, QemuConstants.ARCH_X64),
            (QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN, QemuConstants.ARCH_ARM64),
            (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11, QemuConstants.ARCH_X64),
            (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_OS_9, QemuConstants.ARCH_PPC),
            (QemuConstants.OS_MAC, QemuConstants.SUB_SYSTEM_7, QemuConstants.ARCH_68K),
            (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_CATALINA, QemuConstants.ARCH_X64),
        ]

        for (os, subtype, architecture) in configurations {
            let vm = makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
            try addDrive(to: vm, name: "Bob's disk $(id).qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2, isBootDrive: true)
            let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()

            XCTAssertNoThrow(try QemuRunner.validateQemuCommand(command: command, globalQemuPath: "/nonexistent", configuredQemuPath: qemuDirectory.path) { _, _ in }, subtype)
        }
    }

    func testValidationRejectsTamperedCommands() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()

        XCTAssertThrowsError(try QemuRunner.validateQemuCommand(command: command + " ; touch pwned", globalQemuPath: "/nonexistent", configuredQemuPath: qemuDirectory.path) { _, _ in }) { error in
            guard case ValidationError.unsupportedCommandSyntax = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try QemuRunner.validateQemuCommand(command: command + " -name $(touch pwned)", globalQemuPath: "/nonexistent", configuredQemuPath: qemuDirectory.path) { _, _ in }) { error in
            guard case ValidationError.unsupportedCommandSyntax = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try QemuRunner.validateQemuCommand(command: Utils.shellQuote(qemuDirectory.path + "/qemu-img") + " info disk.img", globalQemuPath: "/nonexistent", configuredQemuPath: qemuDirectory.path) { _, _ in }) { error in
            guard case ValidationError.executableError = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try QemuRunner.validateQemuCommand(command: "/bin/sh -c 'touch pwned'", globalQemuPath: "/nonexistent", configuredQemuPath: qemuDirectory.path) { _, _ in }) { error in
            guard case ValidationError.workingPathError = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testGlobalQemuFolderIsUsedWhenTheVMHasNone() throws {
        qemuSettings = QemuSettings(useBundledQemu: false, qemuPath: Utils.escape(rootDirectory.appendingPathComponent("Global Qemu (arm)").path))
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuPath = nil

        let arguments = try arguments(for: vm)

        XCTAssertEqual(rootDirectory.appendingPathComponent("Global Qemu (arm)").path + "/" + QemuConstants.ARCH_X64, arguments.first)
    }

    func testBundledQemuIsUsedWhenEnabledInPreferences() {
        let settings = QemuSettings(useBundledQemu: true, qemuPath: qemuDirectory.path)
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuPath = nil

        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(settings))
        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(for: vm, settings))
        XCTAssertTrue(QemuUtils.usesBundledQemu(vm, settings))
    }

    func testVMQemuPathOverridesTheBundledQemu() {
        let settings = QemuSettings(useBundledQemu: true, qemuPath: qemuDirectory.path)
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        XCTAssertEqual(qemuDirectory.path, QemuUtils.getQemuPath(for: vm, settings))
        XCTAssertFalse(QemuUtils.usesBundledQemu(vm, settings))
    }

    func testBundledQemuChoiceKeepsTheVMQemuPath() {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.useBundledQemu = true

        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(for: vm))
        XCTAssertEqual(qemuDirectory.path, vm.qemuPath)

        vm.useBundledQemu = nil

        XCTAssertEqual(qemuDirectory.path, QemuUtils.getQemuPath(for: vm))
    }

    func testVMCanUseTheGlobalCustomQemuWhilePreferencesUseTheBundledOne() {
        let settings = QemuSettings(useBundledQemu: true, qemuPath: qemuDirectory.path)
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuPath = nil
        vm.useBundledQemu = false

        XCTAssertEqual(qemuDirectory.path, QemuUtils.getQemuPath(for: vm, settings))
    }

    func testVMCanUseTheBundledQemuWhilePreferencesUseACustomOne() {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuPath = nil
        vm.useBundledQemu = true

        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(for: vm))
    }

    func testBundledQemuGetsItsFirmwareAndAudioOptions() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.qemuPath = nil
        vm.useBundledQemu = true

        let arguments = try arguments(for: vm)

        XCTAssertEqual(QemuUtils.bundledQemuPath + "/" + QemuConstants.ARCH_X64, arguments.first)
        XCTAssertTrue(values(of: "-L", in: arguments).contains(QemuUtils.bundledQemuDataPath))
        XCTAssertTrue(values(of: "-audio", in: arguments).contains("coreaudio"))
    }

    func testCustomQemuGetsNoBundledOptions() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        let arguments = try arguments(for: vm)

        XCTAssertFalse(values(of: "-L", in: arguments).contains(QemuUtils.bundledQemuDataPath))
        XCTAssertFalse(values(of: "-audio", in: arguments).contains("coreaudio"))
    }

    func testVideoDeviceDefaultsToTheSubtypeOne() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.videoDevice = nil

        XCTAssertTrue(try values(of: "-device", in: arguments(for: vm)).contains(Utils.getVideoForSubType(QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN)))
    }

    func test3DAccelerationUsesTheOpenGLVideoDevice() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.videoDevice = QemuConstants.VGA_VIRTIO_GPU
        vm.enable3DAcceleration = true

        let arguments = try arguments(for: vm)

        XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.VGA_VIRTIO_GPU_GL))
        XCTAssertFalse(values(of: "-device", in: arguments).contains(QemuConstants.VGA_VIRTIO_GPU))
        XCTAssertEqual(["default,show-cursor=off,gl=on"], values(of: "-display", in: arguments))
    }

    func testConfiguredQemuDisplayIsUsed() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)
        vm.qemuDisplay = "cocoa"

        XCTAssertEqual(["cocoa,show-cursor=on"], try values(of: "-display", in: arguments(for: vm)))
    }

    func testHardwareAccelerationNeedsANativeHostAndHvf() throws {
        for architecture in [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64] {
            let enabled = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: architecture)
            enabled.hvf = true
            XCTAssertEqual(isNativeHost(for: architecture) ? [QemuConstants.ACCEL_HVF] : [], try values(of: "-accel", in: arguments(for: enabled)), architecture)

            let disabled = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: architecture)
            disabled.hvf = false
            XCTAssertTrue(try values(of: "-accel", in: arguments(for: disabled)).isEmpty, architecture)
        }
    }

    func testAppleNetworkAttachmentsFallBackToTheSubtypeNetworkCard() throws {
        for attachment in [QemuConstants.ATTACHMENT_NAT, QemuConstants.ATTACHMENT_BRIDGED, QemuConstants.ATTACHMENT_VMNET] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
            vm.networkDevice = attachment

            let expected = Utils.getNetworkForSubType(QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN, MacMulatorConstants.QEMU_VM) + ",netdev=network-0"
            XCTAssertTrue(try values(of: "-device", in: arguments(for: vm)).contains(expected), attachment)
        }
    }

    func testForwardedNetworksUseTheMacMulatorSockets() throws {
        for networkMode in [QemuConstants.NETWORK_MODE_VMNET, QemuConstants.NETWORK_MODE_BRIDGED] {
            let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)
            vm.networkMode = networkMode
            vm.macAddress = "52:54:00:12:34:56"
            let socketPaths = QemuUtils.networkSocketPaths(forVMAt: vm.path)

            let arguments = try arguments(for: vm)

            XCTAssertEqual(["dgram,local.type=unix,local.path=" + socketPaths.qemu + ",remote.type=unix,remote.path=" + socketPaths.macMulator + ",id=network-0"], values(of: "-netdev", in: arguments), networkMode)
            XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.NETWORK_VMXNET3 + ",netdev=network-0,mac=52:54:00:12:34:56"), networkMode)
            // Port mappings and user mode cards would bypass the forwarded network
            XCTAssertFalse(arguments.contains { $0.contains("hostfwd=") }, networkMode)
            XCTAssertTrue(values(of: "-nic", in: arguments).isEmpty, networkMode)
        }
    }

    func testDisabledNetworkIgnoresTheNetworkMode() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
        vm.networkEnabled = false

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["none"], values(of: "-nic", in: arguments))
        XCTAssertTrue(values(of: "-netdev", in: arguments).isEmpty)
    }

    func testSecureBootFirmware() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        let disk = try addDrive(to: vm, name: "disk-0.qcow2", mediaType: QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_QCOW2, isBootDrive: true)
        let efiVars = try addDrive(to: vm, name: "efi-vars-0.fd", mediaType: QemuConstants.MEDIATYPE_EFI_SECURE_VARS, format: QemuConstants.FORMAT_RAW)
        let efi = try addDrive(to: vm, name: "efi-0.fd", mediaType: QemuConstants.MEDIATYPE_EFI_SECURE, format: QemuConstants.FORMAT_RAW)

        XCTAssertEqual([
            "if=pflash,format=raw,unit=0,file.filename=" + efi.path + ",file.locking=off",
            "if=pflash,format=raw,unit=1,file=" + efiVars.path,
            "file=" + disk.path + ",format=qcow2,index=0,media=disk",
        ], try values(of: "-drive", in: arguments(for: vm)))
    }

    func testOpenCoreDriveIsADisk() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)
        let openCore = try addDrive(to: vm, name: "opencore-0.img", mediaType: QemuConstants.MEDIATYPE_OPENCORE, format: QemuConstants.FORMAT_RAW)

        XCTAssertEqual(["file=" + openCore.path + ",format=raw,index=1,media=disk"], try values(of: "-drive", in: arguments(for: vm)))
    }

    func testOpenCoreDriveIsAnNvmeDriveForWindows11() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        let openCore = try addDrive(to: vm, name: "opencore-0.img", mediaType: QemuConstants.MEDIATYPE_OPENCORE, format: QemuConstants.FORMAT_RAW)

        let arguments = try arguments(for: vm)

        XCTAssertEqual(["file=" + openCore.path + ",if=none,id=nvme_1,index=1,cache=writethrough"], values(of: "-drive", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains("nvme,drive=nvme_1,serial=MACMULATOR_NVME_1"))
    }

    func testMacOSInstallerAppBootsFromItsDiskImage() throws {
        let installers = [
            (QemuConstants.SUB_MAC_SIERRA, "/Contents/SharedSupport/InstallESD.dmg"),
            (QemuConstants.SUB_MAC_CATALINA, "/Contents/SharedSupport/BaseSystem.dmg"),
            (QemuConstants.SUB_MAC_BIG_SUR, "/Contents/SharedSupport/SharedSupport.dmg"),
        ]

        for (subtype, diskImage) in installers {
            let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: subtype, architecture: QemuConstants.ARCH_X64)
            let installer = try addInstallerApp(to: vm, name: "Install macOS.app")

            XCTAssertEqual(["file=" + installer.path + diskImage + ",format=raw,index=0,media=cdrom"], try values(of: "-drive", in: arguments(for: vm)), subtype)
        }
    }

    func testAppBundlesAreUsedAsIsForOtherSystems() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let image = try addInstallerApp(to: vm, name: "Installer.app")

        XCTAssertEqual(["file=" + image.path + ",format=raw,index=0,media=cdrom"], try values(of: "-drive", in: arguments(for: vm)))
    }

    func testCloudInitVolumeNeedsProvisioningInformation() throws {
        let unprovisioned = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        XCTAssertFalse(try values(of: "-drive", in: arguments(for: unprovisioned)).contains { $0.contains("id=cidata") })

        let provisioned = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        provisioned.provisioningInformation = try makeProvisioningInformation()
        XCTAssertEqual(["if=none,id=cidata,format=raw,readonly=on,file=" + CloudInitVolume.path(for: provisioned)], try values(of: "-drive", in: arguments(for: provisioned)))
    }

    func testCloudInitVolumeOnlyForSupportedSystems() throws {
        let configurations = [
            (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11, QemuConstants.ARCH_X64),
            (QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN, QemuConstants.ARCH_PPC),
        ]

        for (os, subtype, architecture) in configurations {
            let vm = makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
            vm.provisioningInformation = try makeProvisioningInformation()

            XCTAssertFalse(try values(of: "-drive", in: arguments(for: vm)).contains { $0.contains("id=cidata") }, os + " " + architecture)
        }
    }

    func testI386Hardware() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X86)

        let arguments = try arguments(for: vm)

        XCTAssertEqual([QemuConstants.MACHINE_TYPE_PC], values(of: "-M", in: arguments))
        XCTAssertEqual(["pc-bios"], values(of: "-L", in: arguments))
        XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.VGA_VIRTIO))
        XCTAssertTrue(values(of: "-device", in: arguments).contains(QemuConstants.SOUND_AC97))
    }

    func testPowerPCMachineIsAlwaysAMac99() throws {
        let configurations = [
            (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_OS_9),
            (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_TIGER),
            (QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN),
        ]

        for (os, subtype) in configurations {
            let vm = makeVirtualMachine(os: os, subtype: subtype, architecture: QemuConstants.ARCH_PPC)

            let machine = try XCTUnwrap(values(of: "-M", in: arguments(for: vm)).first)

            XCTAssertTrue([QemuConstants.MACHINE_TYPE_MAC99, QemuConstants.MACHINE_TYPE_MAC99_PMU].contains(machine), subtype + ": " + machine)
        }
    }

    func testPowerPC64Hardware() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_PPC64)

        let arguments = try arguments(for: vm)

        XCTAssertEqual([QemuConstants.MACHINE_TYPE_PSERIES], values(of: "-M", in: arguments))
        XCTAssertTrue(values(of: "-L", in: arguments).isEmpty)
        XCTAssertEqual(["auto-boot?=true", "vga-ndrv?=true"], values(of: "-prom-env", in: arguments))
    }

    func testARMSerialConsole() throws {
        let linux = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM)
        let linuxArguments = try arguments(for: linux)
        XCTAssertEqual([QemuConstants.MACHINE_TYPE_VERSATILEPB], values(of: "-M", in: linuxArguments))
        XCTAssertEqual(["unix:" + QemuUtils.serialSocketPath(forVMAt: linux.path) + ",server=on,wait=off"], values(of: "-serial", in: linuxArguments))

        let other = makeVirtualMachine(os: QemuConstants.OS_OTHER, subtype: QemuConstants.OS_OTHER, architecture: QemuConstants.ARCH_ARM)
        XCTAssertEqual([QemuConstants.SERIAL_STDIO], try values(of: "-serial", in: arguments(for: other)))
    }

    func testIntelMacGuestWith3DUsesParavirtualizedGraphics() throws {
        let accelerated = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)
        accelerated.enable3DAcceleration = true
        let acceleratedArguments = try arguments(for: accelerated)

        let deviceJSON = try XCTUnwrap(values(of: "-device", in: acceleratedArguments).first { $0.hasPrefix("{") })
        let device = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(deviceJSON.utf8)) as? [String: Any])
        XCTAssertEqual(QemuConstants.VGA_APPLE_GFX_PCI, device["driver"] as? String)
        XCTAssertEqual("1280x800@60", (device["display-modes"] as? [String])?.first)
        XCTAssertEqual(["none"], values(of: "-vga", in: acceleratedArguments))
        XCTAssertFalse(values(of: "-device", in: acceleratedArguments).contains(QemuConstants.VGA_VIRTIO_GPU))

        let plain = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)
        plain.enable3DAcceleration = false
        // Also when the VM has virtio-gpu saved, as the older ones do
        plain.videoDevice = QemuConstants.VGA_VIRTIO_GPU
        let plainArguments = try arguments(for: plain)
        XCTAssertTrue(values(of: "-device", in: plainArguments).contains(QemuConstants.VGA_VIRTIO))
        XCTAssertFalse(values(of: "-device", in: plainArguments).contains(QemuConstants.VGA_VIRTIO_GPU))
        XCTAssertEqual(["none"], values(of: "-vga", in: plainArguments))
    }

    func testSharedFolderTagsAreUnique() throws {
        let first = try makeSharedFolder("Docs", in: "Home")
        let second = try makeSharedFolder("Docs", in: "Work")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: first.path, readOnly: false), SharedFolder(path: second.path, readOnly: false)]

        let devices = try values(of: "-device", in: arguments(for: vm)).filter { $0.hasPrefix("virtio-9p-pci") }

        XCTAssertEqual(["virtio-9p-pci,fsdev=virtfs0,mount_tag=mm.Docs,addr=0x10", "virtio-9p-pci,fsdev=virtfs1,mount_tag=mm.Docs_2,addr=0x11"], devices)
    }

    func testLongSharedFolderNamesAreTruncated() throws {
        let folder = try makeSharedFolder(String(repeating: "abcdefghij", count: 4))
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]

        let devices = try values(of: "-device", in: arguments(for: vm)).filter { $0.hasPrefix("virtio-9p-pci") }

        // Tags are limited to 31 bytes, "mm." included
        XCTAssertEqual(["virtio-9p-pci,fsdev=virtfs0,mount_tag=mm." + String(String(repeating: "abcdefghij", count: 4).prefix(28)) + ",addr=0x10"], devices)
    }

    func testOnlyTheFirstEightSharedFoldersAreShared() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = try (1 ... 9).map { try SharedFolder(path: makeSharedFolder("Folder " + String($0)).path, readOnly: false) }

        let arguments = try arguments(for: vm)

        XCTAssertEqual(8, values(of: "-fsdev", in: arguments).count)
        XCTAssertFalse(values(of: "-fsdev", in: arguments).contains { $0.contains("Folder 9") })
        let addresses = values(of: "-device", in: arguments).filter { $0.hasPrefix("virtio-9p-pci") }.compactMap { $0.components(separatedBy: ",addr=").last }
        XCTAssertEqual(["0x10", "0x11", "0x12", "0x13", "0x14", "0x15", "0x16", "0x17"], addresses)
    }

    func testPowerPCSharedFoldersHaveNoLimitNorPinnedSlot() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_PPC)
        vm.sharedFolders = try (1 ... 9).map { try SharedFolder(path: makeSharedFolder("Folder " + String($0)).path, readOnly: false) }

        let devices = try values(of: "-device", in: arguments(for: vm)).filter { $0.hasPrefix("virtio-9p-pci") }

        XCTAssertEqual(9, devices.count)
        XCTAssertEqual("virtio-9p-pci,fsdev=virtfs0,mount_tag=mm.Folder_1", devices.first)
        XCTAssertFalse(devices.contains { $0.contains("addr=") })
    }

    func testIntelMacGuestHasNoVirtFS() throws {
        let folder = try makeSharedFolder("Shared")
        let vm = makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]

        XCTAssertTrue(try values(of: "-fsdev", in: arguments(for: vm)).isEmpty)
    }

    func testSpiceWithOpenGL() throws {
        try makeFakeQemu(architecture: QemuConstants.ARCH_X64)
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.enableSpiceDisplay = true
        vm.enable3DAcceleration = true

        XCTAssertEqual(["unix=on,addr=" + QemuUtils.spiceSocketPath(forVMAt: vm.path) + ",disable-ticketing=on,gl=on"], try values(of: "-spice", in: arguments(for: vm)))
    }

    func testHeadlessSpiceVMSharesFoldersThroughVirtFS() throws {
        try makeFakeQemu(architecture: QemuConstants.ARCH_X64)
        let folder = try makeSharedFolder("Shared")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.enableSpiceDisplay = true
        vm.headless = true
        vm.sharedFolders = [SharedFolder(path: folder.path, readOnly: false)]

        let arguments = try arguments(for: vm)

        // Without a viewer there is no SPICE WebDAV server
        XCTAssertEqual(["local,id=virtfs0,path=" + folder.path + ",security_model=none"], values(of: "-fsdev", in: arguments))
        XCTAssertEqual(["none,show-cursor=off"], values(of: "-display", in: arguments))
    }

    func testSpiceNeedsAQemuThatSupportsIt() throws {
        try makeFakeExecutable(QemuConstants.ARCH_X64, output: "-display cocoa")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        vm.enableSpiceDisplay = true

        XCTAssertTrue(try values(of: "-spice", in: arguments(for: vm)).isEmpty)
    }

    func testValidationUsesTheGlobalQemuFolderWhenTheVMHasNone() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()

        XCTAssertNoThrow(try validate(command, configuredQemuPath: nil, globalQemuPath: qemuDirectory.path))
        XCTAssertThrowsError(try validate(command, configuredQemuPath: nil, globalQemuPath: "/opt/other")) { error in
            guard case ValidationError.workingPathError = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testValidationAcceptsAnEscapedQemuFolder() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()

        XCTAssertNoThrow(try validate(command, configuredQemuPath: Utils.escape(qemuDirectory.path)))
    }

    func testValidationRejectsSudo() throws {
        XCTAssertThrowsError(try validate("sudo " + Utils.shellQuote(qemuDirectory.path + "/" + QemuConstants.ARCH_X64), configuredQemuPath: qemuDirectory.path)) { error in
            guard case ValidationError.sudoNotAllowed = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testValidationRejectsLookalikeExecutables() throws {
        XCTAssertThrowsError(try validate(Utils.shellQuote(qemuDirectory.path + "/" + QemuConstants.ARCH_X64 + "-evil") + " -m 512", configuredQemuPath: qemuDirectory.path)) { error in
            guard case ValidationError.executableError = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try validate(Utils.shellQuote(qemuDirectory.path + "-evil/" + QemuConstants.ARCH_X64) + " -m 512", configuredQemuPath: qemuDirectory.path)) { error in
            guard case ValidationError.workingPathError = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testValidationRejectsUnclosedQuotesAndEmptyCommands() throws {
        for command in [Utils.shellQuote(qemuDirectory.path + "/" + QemuConstants.ARCH_X64) + " -name 'unclosed", "   "] {
            XCTAssertThrowsError(try validate(command, configuredQemuPath: qemuDirectory.path)) { error in
                guard case ValidationError.unsupportedCommandSyntax = error else { return XCTFail("Unexpected error: \(error)") }
            }
        }
    }

    func testValidationSucceedsWithAWorkingQemu() throws {
        try makeFakeExecutable(QemuConstants.QEMU_IMG, output: "qemu-img version 9.2.0")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()
        let completed = expectation(description: "validation")

        try validate(command, configuredQemuPath: qemuDirectory.path) { valid, error in
            XCTAssertTrue(valid)
            XCTAssertNil(error)
            completed.fulfill()
        }

        wait(for: [completed], timeout: 10)
    }

    func testValidationSucceedsWithAWorkingQemuInAnEscapedFolder() throws {
        // Preferences stores the Qemu folder escaped (e.g. "Qemu\ folder")
        try makeFakeExecutable(QemuConstants.QEMU_IMG, output: "qemu-img version 9.2.0")
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()
        let configured = expectation(description: "configured folder")
        let global = expectation(description: "global folder")

        try validate(command, configuredQemuPath: Utils.escape(qemuDirectory.path)) { valid, error in
            XCTAssertTrue(valid)
            XCTAssertNil(error)
            configured.fulfill()
        }
        try validate(command, configuredQemuPath: nil, globalQemuPath: Utils.escape(qemuDirectory.path)) { valid, error in
            XCTAssertTrue(valid)
            XCTAssertNil(error)
            global.fulfill()
        }

        wait(for: [configured, global], timeout: 10)
    }

    func testValidationFailsWithoutAWorkingQemu() throws {
        let vm = makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()
        let completed = expectation(description: "validation")

        try validate(command, configuredQemuPath: qemuDirectory.path) { valid, error in
            completed.fulfill()
            XCTAssertFalse(valid)
            guard case .genericError? = error else { return XCTFail("Unexpected error: \(String(describing: error))") }
        }

        wait(for: [completed], timeout: 10)
    }

    private func makeVirtualMachine(os: String, subtype: String, architecture: String) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
        vm.path = vmDirectory.path
        vm.qemuPath = qemuDirectory.path
        vm.memory = 4096
        vm.cpus = 4
        vm.displayResolution = "1280x800x32"
        // Default mappings take host ports unique across the app, which vary from run to run
        vm.portMappings = [PortMapping(name: "SSH", vmPort: 22, hostPort: 2222)]
        return vm
    }

    @discardableResult
    private func addDrive(to vm: VirtualMachine, name: String, mediaType: String, format: String, isBootDrive: Bool = false) throws -> VirtualDrive {
        // Drives must exist, or they are reported as missing to the user
        let path = vmDirectory.appendingPathComponent(name).path
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data()))
        let drive = VirtualDrive(path: path, name: (name as NSString).deletingPathExtension, format: format, mediaType: mediaType, size: 0)
        drive.isBootDrive = isBootDrive
        vm.addVirtualDrive(drive)
        return drive
    }

    private func addInstallerApp(to vm: VirtualMachine, name: String) throws -> VirtualDrive {
        let path = vmDirectory.appendingPathComponent(name).path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let drive = VirtualDrive(path: path, name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0)
        drive.isBootDrive = true
        vm.addVirtualDrive(drive)
        return drive
    }

    private func makeProvisioningInformation() throws -> ProvisioningInformation {
        // Decoded rather than created: the initializer would store a password in the user's keychain
        let json = #"{"userFullName": "Bob", "userName": "bob", "automaticLogin": false, "enableSSh": true, "passwordKeychainId": "QemuRunnerTest"}"#
        return try JSONDecoder().decode(ProvisioningInformation.self, from: Data(json.utf8))
    }

    private func makeSharedFolder(_ name: String, in parent: String = "Shared folders") throws -> URL {
        let folder = rootDirectory.appendingPathComponent(parent).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makeFakeQemu(architecture: String) throws {
        // Enough for the capabilities check to find SPICE
        try makeFakeExecutable(architecture, output: "-spice [port=<port>][,tls-port=<tls-port>]")
    }

    private func makeFakeExecutable(_ name: String, output: String) throws {
        // The pause lets the output be read before the process exits
        try FileManager.default.createDirectory(at: qemuDirectory, withIntermediateDirectories: true)
        let executable = qemuDirectory.appendingPathComponent(name)
        try ("#!/bin/sh\necho " + Utils.shellQuote(output) + "\nsleep 0.2\n").write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    private func isNativeHost(for architecture: String) -> Bool {
        let hostArchitecture = architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.HOST_ARM64 : QemuConstants.HOST_X86_64
        return Utils.hostArchitecture() == hostArchitecture && !Utils.isRunningInEmulation()
    }

    private func validate(_ command: String, configuredQemuPath: String?, globalQemuPath: String = "/nonexistent", uponCompletion callback: @escaping (Bool, ValidationError?) -> Void = { _, _ in }) throws {
        try QemuRunner.validateQemuCommand(command: command, globalQemuPath: globalQemuPath, configuredQemuPath: configuredQemuPath, uponCompletion: callback)
    }

    private func arguments(for vm: VirtualMachine) throws -> [String] {
        let command = QemuRunner(virtualMachine: vm, qemuSettings: qemuSettings).getQemuCommand()
        return try XCTUnwrap(Shell.splitArguments(command), command)
    }

    private func values(of option: String, in arguments: [String]) -> [String] {
        arguments.indices.filter { arguments[$0] == option && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
    }
}
