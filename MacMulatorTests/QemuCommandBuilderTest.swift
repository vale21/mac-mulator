//
//  QemuCommandBuilderTest.swift
//  MacMulatorTests
//
//  Created by Vale on 05/12/26.
//

@testable import MacMulator
import XCTest

class QemuCommandBuilderTest: XCTestCase {
    let qemuPath = "/opt/qemu"
    let executable = "/opt/qemu/" + QemuConstants.ARCH_X64
    let unsafePath = "/VMs/Bob's VM; rm -rf ~ | `id` & $(touch pwned) \"x\" (y)"

    func testMinimalCommand() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)

        XCTAssertEqual([executable, "-rtc", "base=localtime,clock=host"], try arguments(of: builder))
    }

    func testOptionsAreBuiltInOrder() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withSerial("stdio")
            .withBios("pc-bios")
            .withCpus(2)
            .withBootArg("c")
            .withAccel("hvf")
            .withVga("virtio-gpu")
            .withShowCursor(true)
            .withDisplay("cocoa")
            .withCpu("host")
            .withUsb(true)
            .withDevice("usb-kbd")
            .withMachine("q35", [])
            .withMemory(2048)
            .withGraphics("1024x768x32")
            .withSound("intel-hda")
            .withAutoBoot(true)
            .withVgaEnabled(false)
            .withDrive(file: "/VMs/disk.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)
            .withNetwork(name: "network-0", device: "virtio-net-pci", macAddress: nil)
            .withQmpSocket("/tmp/qmp.sock")
            .withRtcLocalTime(false)

        XCTAssertEqual([
            executable,
            "-serial", "stdio",
            "-L", "pc-bios",
            "-smp", "cores=2,threads=1,sockets=1,maxcpus=2",
            "-boot", "c",
            "-accel", "hvf",
            "-device", "virtio-gpu",
            "-vga", "none",
            "-display", "cocoa,show-cursor=on",
            "-cpu", "host",
            "-usb",
            "-device", "usb-kbd",
            "-M", "q35",
            "-m", "2048",
            "-g", "1024x768x32",
            "-device", "intel-hda",
            "-prom-env", "auto-boot?=true",
            "-prom-env", "vga-ndrv?=false",
            "-drive", "file=/VMs/disk.qcow2,format=qcow2,index=0,media=disk",
            "-netdev", "user,id=network-0",
            "-device", "virtio-net-pci,netdev=network-0",
            "-qmp", "unix:/tmp/qmp.sock,server=on,wait=off",
            "-rtc", "base=utc,clock=host",
        ], try arguments(of: builder))
    }

    func testPCMachinesGetNoDefaultVGACardNextToTheVideoDevice() throws {
        for architecture in [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64] {
            let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: architecture)
                .withVga(QemuConstants.VGA_VIRTIO_GPU)

            XCTAssertEqual(["none"], try values(of: "-vga", in: arguments(of: builder)), architecture)
        }
    }

    func testVideoDeviceThatAlreadyDisablesTheDefaultVGACardIsLeftAlone() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withVga(QemuConstants.VGA_APPLE)

        XCTAssertEqual(["none"], try values(of: "-vga", in: arguments(of: builder)))
    }

    func testOtherMachinesKeepTheirVideoSetup() throws {
        for architecture in [QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC] {
            let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: architecture)
                .withVga(QemuConstants.VGA_VIRTIO_GPU)

            XCTAssertTrue(try values(of: "-vga", in: arguments(of: builder)).isEmpty, architecture)
        }
    }

    func testNoVGAOptionWithoutAVideoDevice() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)

        XCTAssertTrue(try values(of: "-vga", in: arguments(of: builder)).isEmpty)
    }

    func testOptionsAreOnSeparateLines() throws {
        let command = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withMemory(2048)
            .build()

        XCTAssertEqual("'" + executable + "' \\\n    -m 2048 \\\n    -rtc base=localtime,clock=host", command)
    }

    func testQemuPathIsQuoted() throws {
        let builder = QemuCommandBuilder(qemuPath: unsafePath, architecture: QemuConstants.ARCH_ARM64)

        XCTAssertEqual(unsafePath + "/" + QemuConstants.ARCH_ARM64, try arguments(of: builder).first)
    }

    func testEscapedQemuPathIsUnescaped() throws {
        let builder = QemuCommandBuilder(qemuPath: "/Applications/My\\ Qemu\\ \\(arm\\)", architecture: QemuConstants.ARCH_ARM64)

        XCTAssertEqual("/Applications/My Qemu (arm)/" + QemuConstants.ARCH_ARM64, try arguments(of: builder).first)
    }

    func testMachineOptionsAreAppended() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withMachine("q35", ["accel=hvf", "smm=off"])

        XCTAssertEqual(["q35,accel=hvf,smm=off"], try values(of: "-M", in: arguments(of: builder)))
    }

    func testMachineOptionsWithoutMachineAreIgnored() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withMachine(nil, ["accel=hvf"])

        XCTAssertTrue(try values(of: "-M", in: arguments(of: builder)).isEmpty)
    }

    func testDisplayCursorAndAcceleration() throws {
        let hiddenCursor = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDisplay("cocoa")
        XCTAssertEqual(["cocoa,show-cursor=off"], try values(of: "-display", in: arguments(of: hiddenCursor)))

        let accelerated = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnable3D(true)
            .withShowCursor(true)
            .withDisplay("cocoa")
        XCTAssertEqual(["cocoa,show-cursor=on,gl=on"], try values(of: "-display", in: arguments(of: accelerated)))
    }

    func testOptionalValuesAreSkippedWhenNil() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withSerial(nil)
            .withBios(nil)
            .withCpus(nil)
            .withBootArg(nil)
            .withAccel(nil)
            .withVga(nil)
            .withDisplay(nil)
            .withCpu(nil)
            .withDevice(nil)
            .withMachine(nil, [])
            .withMemory(nil)
            .withGraphics(nil)
            .withSound(nil)
            .withAutoBoot(nil)
            .withVgaEnabled(nil)
            .withCloudInitVolume(nil)
            .withTpm(nil, nil)

        XCTAssertEqual([executable, "-rtc", "base=localtime,clock=host"], try arguments(of: builder))
    }

    func testUsbIsAddedOnlyWhenEnabled() throws {
        let disabled = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64).withUsb(false)
        XCTAssertFalse(try arguments(of: disabled).contains("-usb"))

        let enabled = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64).withUsb(true)
        XCTAssertTrue(try arguments(of: enabled).contains("-usb"))
    }

    func testDevicesAndSoundCardsKeepTheirOrder() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDevice("usb-kbd")
            .withSound("intel-hda")
            .withDevice("usb-tablet")
            .withSound("hda-duplex")

        XCTAssertEqual(["usb-kbd", "usb-tablet", "intel-hda", "hda-duplex"], try values(of: "-device", in: arguments(of: builder)))
    }

    func testOpenFirmwareSettings() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_PPC)
            .withAutoBoot(false)
            .withVgaEnabled(true)

        XCTAssertEqual(["auto-boot?=false", "vga-ndrv?=true"], try values(of: "-prom-env", in: arguments(of: builder)))
    }

    func testDiskAndCdromDrives() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDrive(file: "/VMs/disk.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)
            .withDrive(file: "/VMs/install.iso", format: QemuConstants.FORMAT_RAW, index: 1, media: QemuConstants.MEDIATYPE_CDROM)
            .withDrive(file: "/VMs/other.img", format: QemuConstants.FORMAT_UNKNOWN, index: 2, media: QemuConstants.MEDIATYPE_DISK)

        XCTAssertEqual([
            "file=/VMs/disk.qcow2,format=qcow2,index=0,media=disk",
            "file=/VMs/install.iso,format=raw,index=1,media=cdrom",
            "file=/VMs/other.img,index=2,media=disk",
        ], try values(of: "-drive", in: arguments(of: builder)))
    }

    func testNvmeDrive() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDrive(file: "/VMs/nvme.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 3, media: QemuConstants.MEDIATYPE_NVME)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["file=/VMs/nvme.qcow2,if=none,id=nvme_3,index=3,cache=writethrough"], values(of: "-drive", in: arguments))
        XCTAssertEqual(["nvme,drive=nvme_3,serial=MACMULATOR_NVME_3"], values(of: "-device", in: arguments))
    }

    func testNvramDrive() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_PPC)
            .withDrive(file: "/VMs/nvram.img", format: QemuConstants.FORMAT_RAW, index: 1, media: QemuConstants.MEDIATYPE_NVRAM)
            .withDrive(file: "/VMs/nvram-unknown.img", format: QemuConstants.FORMAT_UNKNOWN, index: 2, media: QemuConstants.MEDIATYPE_NVRAM)

        XCTAssertEqual(["file=/VMs/nvram.img,format=raw,if=pflash,index=1", "file=/VMs/nvram-unknown.img,if=pflash,index=1"], try values(of: "-drive", in: arguments(of: builder)))
    }

    func testUsbDiskDrive() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDrive(file: "/VMs/stick.img", format: QemuConstants.FORMAT_RAW, index: 2, media: QemuConstants.MEDIATYPE_USB)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["usb-storage,id=" + QemuUtils.usbImageDeviceId("/VMs/stick.img") + ",drive=drive2,removable=false"], values(of: "-device", in: arguments))
        XCTAssertEqual(["if=none,media=disk,id=drive2,file=/VMs/stick.img,cache=writethrough"], values(of: "-drive", in: arguments))
    }

    func testUsbCdromDrive() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDrive(file: "/VMs/tools.iso", format: QemuConstants.FORMAT_RAW, index: 4, media: QemuConstants.MEDIATYPE_USB_CDROM)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["usb-storage,id=" + QemuUtils.usbImageDeviceId("/VMs/tools.iso") + ",drive=drive4,removable=true,bootindex=4,bus=usb-bus.0"], values(of: "-device", in: arguments))
        XCTAssertEqual(["if=none,format=raw,media=cdrom,id=drive4,file.filename=/VMs/tools.iso,file.locking=off,readonly=on"], values(of: "-drive", in: arguments))
    }

    func testDrivesKeepTheirOrder() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withDrive(file: "/VMs/b.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 1, media: QemuConstants.MEDIATYPE_DISK)
            .withDrive(file: "/VMs/a.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)

        XCTAssertEqual(["file=/VMs/b.qcow2,format=qcow2,index=1,media=disk", "file=/VMs/a.qcow2,format=qcow2,index=0,media=disk"], try values(of: "-drive", in: arguments(of: builder)))
    }

    func testEfiFirmware() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_ARM64)
            .withEfi(file: "/VMs/efi.fd")
            .withEfiVars(file: "/VMs/efi-vars.fd", global: false)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["if=pflash,format=raw,unit=0,file.filename=/VMs/efi.fd,file.locking=off", "if=pflash,format=raw,unit=1,file=/VMs/efi-vars.fd"], values(of: "-drive", in: arguments))
        XCTAssertTrue(values(of: "-global", in: arguments).isEmpty)
    }

    func testSecureBootEfiFirmware() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEfiSecure(file: "/VMs/secure-efi.fd")
            .withEfiVars(file: "/VMs/secure-efi-vars.fd", global: true)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["if=pflash,format=raw,unit=0,file.filename=/VMs/secure-efi.fd,file.locking=off", "if=pflash,format=raw,unit=1,file=/VMs/secure-efi-vars.fd"], values(of: "-drive", in: arguments))
        XCTAssertEqual(["driver=cfi.pflash01,property=secure,value=on"], values(of: "-global", in: arguments))
    }

    func testFirmwareComesBeforeDrives() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_ARM64)
            .withDrive(file: "/VMs/disk.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)
            .withEfi(file: "/VMs/efi.fd")

        XCTAssertEqual(["if=pflash,format=raw,unit=0,file.filename=/VMs/efi.fd,file.locking=off", "file=/VMs/disk.qcow2,format=qcow2,index=0,media=disk"], try values(of: "-drive", in: arguments(of: builder)))
    }

    func testCloudInitVolume() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withCloudInitVolume("/VMs/cidata.iso")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["if=none,id=cidata,format=raw,readonly=on,file=/VMs/cidata.iso"], values(of: "-drive", in: arguments))
        XCTAssertEqual(["virtio-scsi-pci,id=cidata-scsi", "scsi-cd,drive=cidata,bus=cidata-scsi.0"], values(of: "-device", in: arguments))
    }

    func testUserModeNetworkWithPortMappingsAndMacAddress() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withPortMappings([PortMapping(name: "SSH", vmPort: 22, hostPort: 2222), PortMapping(name: "HTTP", vmPort: 80, hostPort: 8080)])
            .withNetwork(name: "network-0", device: "virtio-net-pci", macAddress: "52:54:00:12:34:56")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["user,id=network-0,hostfwd=tcp::2222-:22,hostfwd=tcp::8080-:80"], values(of: "-netdev", in: arguments))
        XCTAssertEqual(["virtio-net-pci,netdev=network-0,mac=52:54:00:12:34:56"], values(of: "-device", in: arguments))
    }

    func testNilPortMappingsKeepNoForwarding() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withPortMappings(nil)
            .withNetwork(name: "network-0", device: "e1000", macAddress: nil)

        XCTAssertEqual(["user,id=network-0"], try values(of: "-netdev", in: arguments(of: builder)))
    }

    func testForwardedNetworkBackendReplacesUserMode() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_ARM64)
            .withPortMappings([PortMapping(name: "SSH", vmPort: 22, hostPort: 2222)])
            .withNetwork(name: "network-0", device: "virtio-net-pci", macAddress: "52:54:00:12:34:56", backend: "dgram,local.type=unix,local.path=/tmp/q.sock")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["dgram,local.type=unix,local.path=/tmp/q.sock,id=network-0"], values(of: "-netdev", in: arguments))
        XCTAssertEqual(["virtio-net-pci,netdev=network-0,mac=52:54:00:12:34:56"], values(of: "-device", in: arguments))
        // A user mode card would give the VM more access than the forwarded network allows
        XCTAssertTrue(values(of: "-nic", in: arguments).isEmpty)
    }

    func testDisabledNetwork() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withNetwork(name: "network-0", device: "virtio-net-pci", macAddress: nil)
            .withNetworkDisabled(true)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["none"], values(of: "-nic", in: arguments))
        XCTAssertTrue(values(of: "-netdev", in: arguments).isEmpty)
        XCTAssertTrue(values(of: "-device", in: arguments).isEmpty)
    }

    func testSpice() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(true, basePath: "/VMs/Linux.qvm")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["unix=on,addr=" + QemuUtils.spiceSocketPath(forVMAt: "/VMs/Linux.qvm") + ",disable-ticketing=on"], values(of: "-spice", in: arguments))
        XCTAssertEqual(["spicevmc,id=spicechannel0,name=vdagent", "spiceport,id=webdav0,name=org.spice-space.webdav.0"], values(of: "-chardev", in: arguments))
        XCTAssertEqual([
            "virtio-serial-pci",
            "virtserialport,chardev=spicechannel0,name=com.redhat.spice.0",
            "virtserialport,chardev=webdav0,name=org.spice-space.webdav.0",
        ], values(of: "-device", in: arguments))
    }

    func testSpiceWithOpenGL() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnable3D(true)
            .withEnableSpice(true, basePath: "/VMs/Linux.qvm")

        XCTAssertEqual(["unix=on,addr=" + QemuUtils.spiceSocketPath(forVMAt: "/VMs/Linux.qvm") + ",disable-ticketing=on,gl=on"], try values(of: "-spice", in: arguments(of: builder)))
    }

    func testSpiceIsSkippedWhenDisabledOrWithoutPath() throws {
        let disabled = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(false, basePath: "/VMs/Linux.qvm")
        XCTAssertTrue(try values(of: "-spice", in: arguments(of: disabled)).isEmpty)

        let unknown = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(nil, basePath: "/VMs/Linux.qvm")
        XCTAssertTrue(try values(of: "-spice", in: arguments(of: unknown)).isEmpty)

        let withoutPath = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(true, basePath: nil)
        XCTAssertTrue(try values(of: "-spice", in: arguments(of: withoutPath)).isEmpty)
    }

    func testGuestAgent() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withGuestAgentSocket("/tmp/ga.sock")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["socket,id=qga0,path=/tmp/ga.sock,server=on,wait=off"], values(of: "-chardev", in: arguments))
        XCTAssertEqual(["virtio-serial-pci", "virtserialport,chardev=qga0,name=org.qemu.guest_agent.0"], values(of: "-device", in: arguments))
    }

    func testHostSensorsPort() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withHostSensorsSocket("/tmp/hs.sock")

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["socket,id=sensors0,path=/tmp/hs.sock,server=on,wait=off"], values(of: "-chardev", in: arguments))
        XCTAssertEqual(["virtio-serial-pci", "virtserialport,chardev=sensors0,name=macmulator.sensors"], values(of: "-device", in: arguments))
    }

    func testGuestAgentAndHostSensorsShareOneSerialController() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withGuestAgentSocket("/tmp/ga.sock")
            .withHostSensorsSocket("/tmp/hs.sock")

        XCTAssertEqual(1, try values(of: "-device", in: arguments(of: builder)).filter { $0 == "virtio-serial-pci" }.count)
    }

    func testSpiceAndGuestAgentShareOneSerialController() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(true, basePath: "/VMs/Linux.qvm")
            .withGuestAgentSocket("/tmp/ga.sock")

        XCTAssertEqual(1, try values(of: "-device", in: arguments(of: builder)).filter { $0 == "virtio-serial-pci" }.count)
    }

    func testQmpSocket() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withQmpSocket("/tmp/qmp.sock")

        XCTAssertEqual(["unix:/tmp/qmp.sock,server=on,wait=off"], try values(of: "-qmp", in: arguments(of: builder)))
    }

    func testVirtFSShares() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withVirtFSShares([
                QemuVirtFSShare(path: "/Users/bob/Shared, Docs", tag: "mm.Shared__Docs", readOnly: false, pciSlot: 0x10),
                QemuVirtFSShare(path: "/Users/bob/Photos", tag: "mm.Photos", readOnly: true, pciSlot: nil),
            ])

        let arguments = try arguments(of: builder)

        XCTAssertEqual([
            "local,id=virtfs0,path=/Users/bob/Shared,, Docs,security_model=none",
            "local,id=virtfs1,path=/Users/bob/Photos,security_model=none,readonly=on",
        ], values(of: "-fsdev", in: arguments))
        XCTAssertEqual([
            "virtio-9p-pci,fsdev=virtfs0,mount_tag=mm.Shared__Docs,addr=0x10",
            "virtio-9p-pci,fsdev=virtfs1,mount_tag=mm.Photos",
        ], values(of: "-device", in: arguments))
    }

    func testTpmWithDefaultDevice() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_ARM64)
            .withTpm("/VMs/Windows.qvm", nil)

        let arguments = try arguments(of: builder)

        XCTAssertEqual(["socket,id=chrtpm,path=" + QemuUtils.tpmSocketPath(forVMAt: "/VMs/Windows.qvm")], values(of: "-chardev", in: arguments))
        XCTAssertEqual(["emulator,id=tpm0,chardev=chrtpm"], values(of: "-tpmdev", in: arguments))
        XCTAssertEqual([QemuConstants.TPM_TIS_DEVICE + ",tpmdev=tpm0"], values(of: "-device", in: arguments))
    }

    func testTpmWithGivenDevice() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withTpm("/VMs/Windows.qvm", QemuConstants.TPM_TIS)

        XCTAssertEqual([QemuConstants.TPM_TIS + ",tpmdev=tpm0"], try values(of: "-device", in: arguments(of: builder)))
    }

    func testUsbRedirectionAddsControllerAndChannelsLast() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(true, basePath: "/VMs/Linux.qvm")
            .withUsbRedirection(channels: 2)
            .withVirtFSShares([QemuVirtFSShare(path: "/Users/me/Docs", tag: "mm.Docs", readOnly: false, pciSlot: 0x10)])
            .withTpm("/VMs/Linux.qvm", nil)

        let arguments = try arguments(of: builder)

        XCTAssertEqual([
            "qemu-xhci,id=usbredir-bus",
            "usb-redir,chardev=usbredirchardev0,id=usbredirdev0,bus=usbredir-bus.0",
            "usb-redir,chardev=usbredirchardev1,id=usbredirdev1,bus=usbredir-bus.0",
        ], Array(values(of: "-device", in: arguments).suffix(3)))
        XCTAssertEqual([
            "spicevmc,name=usbredir,id=usbredirchardev0",
            "spicevmc,name=usbredir,id=usbredirchardev1",
        ], Array(values(of: "-chardev", in: arguments).suffix(2)))
    }

    func testUsbRedirectionNeedsSpice() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEnableSpice(false, basePath: "/VMs/Linux.qvm")
            .withUsbRedirection(channels: QemuConstants.USB_REDIR_CHANNELS)

        let arguments = try arguments(of: builder)

        XCTAssertFalse(arguments.contains { $0.contains(QemuConstants.USB_REDIR) })
    }

    func testPathsWithShellCharactersStayInOneArgument() throws {
        let builder = QemuCommandBuilder(qemuPath: qemuPath, architecture: QemuConstants.ARCH_X64)
            .withEfi(file: unsafePath + "/efi.fd")
            .withEfiVars(file: unsafePath + "/efi-vars.fd", global: false)
            .withDrive(file: unsafePath + "/disk.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 0, media: QemuConstants.MEDIATYPE_DISK)
            .withDrive(file: unsafePath + "/nvme.qcow2", format: QemuConstants.FORMAT_QCOW2, index: 1, media: QemuConstants.MEDIATYPE_NVME)
            .withDrive(file: unsafePath + "/stick.img", format: QemuConstants.FORMAT_RAW, index: 2, media: QemuConstants.MEDIATYPE_USB)
            .withDrive(file: unsafePath + "/tools.iso", format: QemuConstants.FORMAT_RAW, index: 3, media: QemuConstants.MEDIATYPE_USB_CDROM)
            .withCloudInitVolume(unsafePath + "/cidata.iso")
            .withVirtFSShares([QemuVirtFSShare(path: unsafePath, tag: "mm.share", readOnly: false, pciSlot: nil)])
            .withGuestAgentSocket(unsafePath + "/ga.sock")
            .withQmpSocket(unsafePath + "/qmp.sock")

        let arguments = try arguments(of: builder)

        XCTAssertEqual([
            "if=pflash,format=raw,unit=0,file.filename=" + unsafePath + "/efi.fd,file.locking=off",
            "if=pflash,format=raw,unit=1,file=" + unsafePath + "/efi-vars.fd",
            "file=" + unsafePath + "/disk.qcow2,format=qcow2,index=0,media=disk",
            "file=" + unsafePath + "/nvme.qcow2,if=none,id=nvme_1,index=1,cache=writethrough",
            "if=none,media=disk,id=drive2,file=" + unsafePath + "/stick.img,cache=writethrough",
            "if=none,format=raw,media=cdrom,id=drive3,file.filename=" + unsafePath + "/tools.iso,file.locking=off,readonly=on",
            "if=none,id=cidata,format=raw,readonly=on,file=" + unsafePath + "/cidata.iso",
        ], values(of: "-drive", in: arguments))
        XCTAssertEqual(["local,id=virtfs0,path=" + unsafePath + ",security_model=none"], values(of: "-fsdev", in: arguments))
        XCTAssertEqual(["socket,id=qga0,path=" + unsafePath + "/ga.sock,server=on,wait=off"], values(of: "-chardev", in: arguments))
        XCTAssertEqual(["unix:" + unsafePath + "/qmp.sock,server=on,wait=off"], values(of: "-qmp", in: arguments))
    }

    private func arguments(of builder: QemuCommandBuilder) throws -> [String] {
        let command = builder.build()
        return try XCTUnwrap(Shell.splitArguments(command), command)
    }

    private func values(of option: String, in arguments: [String]) -> [String] {
        arguments.indices.filter { arguments[$0] == option && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
    }
}
