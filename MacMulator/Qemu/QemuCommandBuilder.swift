//
//  QemuCommandBuilder.swift
//  MacMulator
//
//  Created by Vale on 05/02/21.
//

import Foundation

struct QemuVirtFSShare {
    let path: String
    let tag: String
    let readOnly: Bool
    let pciSlot: Int?
}

class QemuCommandBuilder {
    var qemuPath: String
    var executable: String
    var showCursor: Bool?
    var serial: String?
    var bios: String?
    var cpus: Int?
    var accel: String?
    var vga: String?
    var display: String?
    var enable3d: Bool?
    var cpu: String?
    var usb: Bool?
    var device: [String] = []
    var bootArg: String?
    var machine: String?
    var memory: Int32?
    var graphics: String?
    var autoBoot: Bool?
    var vgaEnabled: Bool?
    var sound: [String] = []
    var efi: String?
    var efiSecure: String?
    var efiVars: String?
    var globalClause: String?
    var drives: [String] = []
    var cloudInitVolume: String?
    var network: String?
    var spice: String?
    var portMappings: [PortMapping] = []
    var qmpSocketPath: String?
    var guestAgentSocketPath: String?
    var hostSensorsSocketPath: String?
    var virtFSShares: [QemuVirtFSShare] = []
    var rtcLocalTime = true
    var networkDisabled = false
    var tpmPath: String?
    var tpmDevice: String?
    var usbRedirectionChannels = 0

    let FORMATTER = " \\\n    "

    init(qemuPath: String, architecture: String) {
        self.qemuPath = qemuPath
        executable = architecture
    }

    func withShowCursor(_ showCursor: Bool) -> QemuCommandBuilder {
        self.showCursor = showCursor
        return self
    }

    func withSerial(_ serial: String?) -> QemuCommandBuilder {
        self.serial = serial
        return self
    }

    func withBios(_ bios: String?) -> QemuCommandBuilder {
        self.bios = bios
        return self
    }

    func withCpus(_ cpus: Int?) -> QemuCommandBuilder {
        self.cpus = cpus
        return self
    }

    func withAccel(_ accel: String?) -> QemuCommandBuilder {
        self.accel = accel
        return self
    }

    func withVga(_ vga: String?) -> QemuCommandBuilder {
        self.vga = vga
        return self
    }

    func withDisplay(_ display: String?) -> QemuCommandBuilder {
        self.display = display
        return self
    }

    func withEnable3D(_ enable3D: Bool) -> QemuCommandBuilder {
        enable3d = enable3D
        return self
    }

    func withEnableSpice(_ enableSpice: Bool?, basePath: String?) -> QemuCommandBuilder {
        if let enableSpice, enableSpice, let basePath {
            var glOption = ""
            if QemuUtils.isBundledQemu(qemuPath) {
                glOption = ",gl=off"
            }
            if enable3d ?? false {
                glOption = ",gl=on"
            }
            spice = FORMATTER + "-spice unix=on,addr=" + Utils.shellQuote(QemuUtils.spiceSocketPath(forVMAt: basePath)) + ",disable-ticketing=on" + glOption +
                FORMATTER + "-chardev spicevmc,id=spicechannel0,name=vdagent" +
                FORMATTER + "-device virtserialport,chardev=spicechannel0,name=com.redhat.spice.0" +
                FORMATTER + "-chardev spiceport,id=webdav0,name=org.spice-space.webdav.0" +
                FORMATTER + "-device virtserialport,chardev=webdav0,name=org.spice-space.webdav.0"
        }
        return self
    }

    func withCpu(_ cpu: String?) -> QemuCommandBuilder {
        self.cpu = cpu
        return self
    }

    func withUsb(_ usb: Bool) -> QemuCommandBuilder {
        self.usb = usb
        return self
    }

    func withDevice(_ device: String?) -> QemuCommandBuilder {
        if let newDevice = device {
            self.device.append(newDevice)
        }
        return self
    }

    func withBootArg(_ bootArg: String?) -> QemuCommandBuilder {
        self.bootArg = bootArg
        return self
    }

    func withMachine(_ machine: String?, _ options: [String]) -> QemuCommandBuilder {
        self.machine = machine
        if !options.isEmpty {
            let optString = options.joined(separator: ",")
            if let machine = self.machine {
                self.machine = machine + "," + optString
            }
        }
        return self
    }

    func withMemory(_ memory: Int32?) -> QemuCommandBuilder {
        self.memory = memory
        return self
    }

    func withGraphics(_ graphics: String?) -> QemuCommandBuilder {
        self.graphics = graphics
        return self
    }

    func withAutoBoot(_ autoBoot: Bool?) -> QemuCommandBuilder {
        self.autoBoot = autoBoot
        return self
    }

    func withVgaEnabled(_ vgaEnabled: Bool?) -> QemuCommandBuilder {
        self.vgaEnabled = vgaEnabled
        return self
    }

    func withSound(_ sound: String?) -> QemuCommandBuilder {
        if let soudHw = sound {
            self.sound.append(soudHw)
        }
        return self
    }

    func withDrive(file: String, format: String, index: Int, media: String) -> QemuCommandBuilder {
        if media == QemuConstants.MEDIATYPE_USB_CDROM {
            var driveString = FORMATTER + "-device usb-storage,id=" + QemuUtils.usbImageDeviceId(file) + ",drive=drive" + String(index) + ",removable=true,bootindex=" + String(index) + ",bus=usb-bus.0"
            driveString.append(FORMATTER + " -drive if=none,format=raw,media=cdrom,id=drive" + String(index) + ",file.filename=" + Utils.shellQuote(file) + ",file.locking=off,readonly=on")
            drives.append(driveString)
        } else if media == QemuConstants.MEDIATYPE_USB {
            var driveString = FORMATTER + "-device usb-storage,id=" + QemuUtils.usbImageDeviceId(file) + ",drive=drive" + String(index) + ",removable=false"
            driveString.append(" -drive if=none,media=disk,id=drive" + String(index) + ",file=" + Utils.shellQuote(file) + ",cache=writethrough")
            drives.append(driveString)
        } else if media == QemuConstants.MEDIATYPE_NVME {
            var driveString = FORMATTER + "-drive file=" + Utils.shellQuote(file)
            driveString.append(",if=none,id=nvme_" + String(index) + ",index=" + String(index) + ",cache=writethrough")
            driveString.append(" -device nvme,drive=nvme_" + String(index) + ",serial=MACMULATOR_NVME_" + String(index))
            drives.append(driveString)
        } else if media == QemuConstants.MEDIATYPE_NVRAM {
            var driveString = FORMATTER + "-drive file=" + Utils.shellQuote(file)
            if format != QemuConstants.FORMAT_UNKNOWN {
                driveString.append(",format=" + format)
            }
            driveString.append(",if=pflash,index=1")
            drives.append(driveString)
        } else {
            var driveString = FORMATTER + "-drive file=" + Utils.shellQuote(file)
            if format != QemuConstants.FORMAT_UNKNOWN {
                driveString.append(",format=" + format)
            }
            driveString.append(",index=" + String(index) + ",media=" + media)
            drives.append(driveString)
        }
        return self
    }

    /// The cloud-init volume is a read-only CD-ROM on its own virtio SCSI controller: it takes no drive index and no place in the boot order
    func withCloudInitVolume(_ file: String?) -> QemuCommandBuilder {
        cloudInitVolume = file
        return self
    }

    func withEfi(file: String) -> QemuCommandBuilder {
        efi = Utils.shellQuote(file)
        return self
    }

    func withEfiSecure(file: String) -> QemuCommandBuilder {
        efiSecure = Utils.shellQuote(file)
        return self
    }

    func withEfiVars(file: String, global: Bool) -> QemuCommandBuilder {
        efiVars = Utils.shellQuote(file)
        globalClause = global ? FORMATTER + "-global driver=cfi.pflash01,property=secure,value=on" : ""
        return self
    }

    func withPortMappings(_ portMappings: [PortMapping]?) -> QemuCommandBuilder {
        if let mappings = portMappings {
            self.portMappings = mappings
        }
        return self
    }

    func withNetwork(name: String, device: String, macAddress: String?, backend: String? = nil) -> QemuCommandBuilder {
        if let backend {
            network = FORMATTER + "-netdev " + backend + ",id=" + name
        } else {
            network = FORMATTER + "-netdev user,id=" + name
            for mapping in portMappings {
                network = network! + ",hostfwd=tcp::" + String(mapping.hostPort) + "-:" + String(mapping.vmPort)
            }
        }

        if let macAddress {
            network = network! + FORMATTER + "-device " + device + ",netdev=" + name + ",mac=" + macAddress
        } else {
            network = network! + FORMATTER + "-device " + device + ",netdev=" + name
        }
        return self
    }

    func withUsbRedirection(channels: Int) -> QemuCommandBuilder {
        usbRedirectionChannels = channels
        return self
    }

    func withQmpSocket(_ qmpSocketPath: String) -> QemuCommandBuilder {
        self.qmpSocketPath = qmpSocketPath
        return self
    }

    func withVirtFSShares(_ virtFSShares: [QemuVirtFSShare]) -> QemuCommandBuilder {
        self.virtFSShares = virtFSShares
        return self
    }

    func withRtcLocalTime(_ rtcLocalTime: Bool) -> QemuCommandBuilder {
        self.rtcLocalTime = rtcLocalTime
        return self
    }

    func withGuestAgentSocket(_ guestAgentSocketPath: String) -> QemuCommandBuilder {
        self.guestAgentSocketPath = guestAgentSocketPath
        return self
    }

    func withHostSensorsSocket(_ hostSensorsSocketPath: String) -> QemuCommandBuilder {
        self.hostSensorsSocketPath = hostSensorsSocketPath
        return self
    }

    func withNetworkDisabled(_ networkDisabled: Bool) -> QemuCommandBuilder {
        self.networkDisabled = networkDisabled
        return self
    }

    func withTpm(_ tpmPath: String?, _ tpmDevice: String?) -> QemuCommandBuilder {
        self.tpmPath = tpmPath
        self.tpmDevice = tpmDevice
        return self
    }

    func build() -> String {
        var cmd = Utils.shellQuote(Utils.unescape(qemuPath) + "/" + executable)
        if QemuUtils.isBundledQemu(qemuPath) {
            // The bundled Qemu cannot locate its firmware relative to the executable: point it to the app's copy.
            cmd += FORMATTER + "-L " + Utils.shellQuote(QemuUtils.bundledQemuDataPath)
            cmd += FORMATTER + "-audio coreaudio"
        }
        if let serial {
            cmd += FORMATTER + "-serial " + serial
        }
        if let bios {
            cmd += FORMATTER + "-L " + bios
        }
        if let cpus {
            cmd += FORMATTER + "-smp cores=" + String(cpus) + ",threads=1,sockets=1,maxcpus=" + String(cpus)
        }
        if let bootArg {
            cmd += FORMATTER + "-boot " + bootArg
        }
        if let accel {
            cmd += FORMATTER + "-accel " + accel
        }
        if let vga {
            cmd += FORMATTER + "-device " + vga
            if [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64].contains(executable), !vga.contains("-vga none") {
                // Unless told otherwise, the PC machines add a standard VGA card next to any device that is not VGA
                // compatible (virtio-gpu): the guest draws on that card, and the viewer shows the other one
                cmd += FORMATTER + "-vga none"
            }
        }
        if let display {
            cmd += FORMATTER + "-display " + display + ",show-cursor="
            if let showCursor, showCursor {
                cmd += "on"
            } else {
                cmd += "off"
            }
            // The "none" display of the bundled (UTM) Qemu refuses gl=on.
            if enable3d ?? false, !QemuUtils.isBundledQemu(qemuPath) {
                cmd += ",gl=on"
            }
        }
        if let cpu {
            cmd += FORMATTER + "-cpu " + cpu
        }
        if let usb, usb {
            cmd += FORMATTER + "-usb"
        }
        if networkDisabled {
            // Without it Qemu adds a default network card
            cmd += FORMATTER + "-nic none"
        }
        for device in device {
            cmd += FORMATTER + "-device " + device
        }
        if let machine {
            cmd += FORMATTER + "-M " + machine
        }
        if let memory {
            cmd += FORMATTER + "-m " + String(memory)
        }
        if let graphics {
            cmd += FORMATTER + "-g " + graphics
        }
        for sound in sound {
            cmd += FORMATTER + "-device " + sound
        }
        if let autoBoot {
            cmd += FORMATTER + "-prom-env 'auto-boot?=" + String(autoBoot) + "'"
        }
        if let vgaEnabled {
            cmd += FORMATTER + "-prom-env 'vga-ndrv?=" + String(vgaEnabled) + "'"
        }
        if let efi {
            cmd += FORMATTER + "-drive if=pflash,format=raw,unit=0,file.filename=" + efi + ",file.locking=off"
        }
        if let efiSecure {
            cmd += FORMATTER + "-drive if=pflash,format=raw,unit=0,file.filename=" + efiSecure + ",file.locking=off"
        }
        if let efiVars {
            cmd += FORMATTER + "-drive if=pflash,format=raw,unit=1,file=" + efiVars + globalClause!
        }
        for drive in drives {
            cmd += " " + drive
        }
        if let cloudInitVolume {
            cmd += FORMATTER + "-drive if=none,id=cidata,format=raw,readonly=on,file=" + Utils.shellQuote(cloudInitVolume)
            // A CD-ROM (/dev/sr0 in Linux) does not take the name of a disk: a virtio disk would become vda, and the VM disk vdb
            cmd += FORMATTER + "-device virtio-scsi-pci,id=cidata-scsi"
            cmd += FORMATTER + "-device scsi-cd,drive=cidata,bus=cidata-scsi.0"
        }
        if let network, !networkDisabled {
            cmd += " " + network
        }
        if spice != nil || guestAgentSocketPath != nil || hostSensorsSocketPath != nil {
            // The SPICE agent, SPICE WebDAV, QEMU guest agent and sensors channels share one virtio serial controller
            cmd += FORMATTER + "-device virtio-serial-pci"
        }
        if let spice {
            cmd += " " + spice
        }
        for (index, share) in virtFSShares.enumerated() {
            // With security_model=none, Qemu reads and writes as the Mac user and ignores the ownership set by the guest
            cmd += FORMATTER + "-fsdev local,id=virtfs" + String(index) + ",path=" + Utils.shellQuote(share.path.replacingOccurrences(of: ",", with: ",,")) + ",security_model=none" + (share.readOnly ? ",readonly=on" : "")
            cmd += FORMATTER + "-device virtio-9p-pci,fsdev=virtfs" + String(index) + ",mount_tag=" + share.tag + (share.pciSlot.map { ",addr=0x" + String($0, radix: 16) } ?? "")
        }
        if let guestAgentSocketPath {
            cmd += FORMATTER + "-chardev socket,id=qga0,path=" + Utils.shellQuote(guestAgentSocketPath) + ",server=on,wait=off"
            cmd += FORMATTER + "-device virtserialport,chardev=qga0,name=org.qemu.guest_agent.0"
        }
        if let hostSensorsSocketPath {
            cmd += FORMATTER + "-chardev socket,id=sensors0,path=" + Utils.shellQuote(hostSensorsSocketPath) + ",server=on,wait=off"
            cmd += FORMATTER + "-device virtserialport,chardev=sensors0,name=" + MacMulatorConstants.MACMULATOR_SENSORS_VIRTIO_PORT_NAME
        }
        if let qmpSocketPath {
            cmd += FORMATTER + "-qmp unix:" + Utils.shellQuote(qmpSocketPath) + ",server=on,wait=off"
        }
        cmd += FORMATTER + "-rtc base=" + (rtcLocalTime ? "localtime" : "utc") + ",clock=host"
        if let tpmPath {
            let device = tpmDevice != nil ? tpmDevice! : QemuConstants.TPM_TIS_DEVICE
            cmd += FORMATTER + "-chardev socket,id=chrtpm,path=" + Utils.shellQuote(QemuUtils.tpmSocketPath(forVMAt: tpmPath)) + " -tpmdev emulator,id=tpm0,chardev=chrtpm -device " + device + ",tpmdev=tpm0"
        }
        if spice != nil, usbRedirectionChannels > 0 {
            // Last, so that its PCI slot is picked after every other device: the slots of disks and pinned 9p devices stay the same
            cmd += FORMATTER + "-device " + QemuConstants.QEMU_XHCI + ",id=" + QemuConstants.USB_REDIR_BUS
            for index in 0 ..< usbRedirectionChannels {
                cmd += FORMATTER + "-chardev spicevmc,name=usbredir,id=usbredirchardev" + String(index)
                cmd += FORMATTER + "-device " + QemuConstants.USB_REDIR + ",chardev=usbredirchardev" + String(index) + ",id=usbredirdev" + String(index) + ",bus=" + QemuConstants.USB_REDIR_BUS + ".0"
            }
        }

        return cmd
    }
}
