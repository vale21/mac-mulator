//
//  MacMulatorConstants.swift
//  MacMulator
//
//  Created by Vale on 23/02/21.
//

import Foundation
import UniformTypeIdentifiers

// MacMulator ships in two flavors, selected by the build target through
// SWIFT_ACTIVE_COMPILATION_CONDITIONS (and GCC_PREPROCESSOR_DEFINITIONS for ObjC):
//  - ENTHUSIAST: universal binary, not sandboxed, runs Qemu from a user-provided directory.
//  - APPSTORE:   universal binary, sandboxed, bundles Qemu inside the app. It has no OpenCore and no SMC key, so its only
//                macOS guests are the Apple VMs (macOS Monterey and later, on Apple Silicon hosts).
// Guard against a target that defines both or neither.
#if APPSTORE && ENTHUSIAST
    #error("Only one of APPSTORE and ENTHUSIAST may be defined for a target")
#elseif !APPSTORE && !ENTHUSIAST
    #error("Either APPSTORE or ENTHUSIAST must be defined in SWIFT_ACTIVE_COMPILATION_CONDITIONS")
#endif

class MacMulatorConstants {
    static let VM_EXTENSION = "qvm"
    static let VM_CONTENT_TYPE = UTType(exportedAs: "it.valedev.macmulator.vm")
    static let DISK_EXTENSION = "qvd"
    static let EFI_EXTENSION = "fd"
    static let IMG_EXTENSION = "img"
    static let ISO_EXTENSION = "iso"
    static let IPSW_EXTENSION = "ipsw"
    static let VHD_EXTENSION = "vhd"
    static let VHDX_EXTENSION = "vhdx"
    static let INFO_PLIST = "Info.plist"
    static let SAVE_FILE_NAME = "SaveFile.qvs"
    static let SCREENSHOT_FILE_NAME = "Screenshot.qvs"

    static let NEW_VM_SEGUE = "newVMSegue"
    static let EDIT_VM_SEGUE = "editVMSegue"
    static let NEW_DISK_SEGUE = "newDiskSegue"
    static let IMPORT_DRIVE_CONTROLLER = "importDriveViewController"
    static let CREATE_IMAGE_FROM_FOLDER_CONTROLLER = "createImageFromFolderViewController"
    static let CONVERT_VM_CONTROLLER = "convertVMViewController"
    static let EDIT_DISK_SEGUE = "editDiskSegue"
    static let CREATE_DISK_FILE_SEGUE = "createDiskFileSegue"
    static let CREATE_VM_FILE_SEGUE = "createVmFileSegue"
    static let SHOW_DRIVE_INFO_SEGUE = "showDriveInfoSegue"
    static let PREFERENCES_SEGUE = "preferencesSegue"
    static let SHOW_CONSOLE_SEGUE = "showConsoleSegue"
    static let SHOW_VM_VIEW_SEGUE = "showVMViewSegue"
    static let SHOW_SPICE_VIEW_SEGUE = "showSpiceViewSegue"
    static let SHOW_INSTALLING_OS_SEGUE = "showInstallingOSSegue"
    static let NEW_PORT_MAPPING_SEGUE = "newPortmappingSegue"
    static let EDIT_PORT_MAPPING_SEGUE = "editPortMappingSegue"
    static let SHOW_PAUSE_RESUME_VM_SEGUE = "showPauseResumeVMSegue"
    static let START_VM_SEGUE = "startVMSegue"
    static let CONVERT_VM_SEGUE = "convertVMSegue"
    static let DELETE_SNAPSHOT_SEGUE = "deleteSnapshotSegue"
    static let RESTORE_SNAPSHOT_SEGUE = "restoreSnapshotSegue"
    static let SHOW_PROVISIONING_OPTIONS_SEGUE = "showProvisioningOptionsSegue"
    static let SHOW_CLONE_VIEW_SEGUE = "showCloneViewSegue"
    static let NEW_VMNET_NETWORK_SEGUE = "newVmnetNetworkSegue"
    static let EDIT_VMNET_NETWORK_SEGUE = "editVmnetNetworkSegue"

    static let SNAPSHOTS_CHANGED_NOTIFICATION = Notification.Name("MacMulator.snapshotsChanged")
    static let SHARED_FOLDERS_CHANGED_NOTIFICATION = Notification.Name("MacMulator.sharedFoldersChanged")
    static let VMNET_NETWORKS_CHANGED_NOTIFICATION = Notification.Name("MacMulator.vmnetNetworksChanged")
    static let VM_PAUSE_STATE_CHANGED_NOTIFICATION = Notification.Name("MacMulator.vmPauseStateChanged")
    static let VM_RUN_STATE_CHANGED_NOTIFICATION = Notification.Name("MacMulator.vmRunStateChanged")
    static let VM_MENUS_REFRESHED_NOTIFICATION = Notification.Name("MacMulator.vmMenusRefreshed")
    static let VM_TOOLBAR_CHANGED_NOTIFICATION = Notification.Name("MacMulator.vmToolbarChanged")

    static let PREFERENCE_KEY_SAVED_VMS = "savedVMs"
    static let PREFERENCE_KEY_VMS_FOLDER_PATH = "vmsFolderPath"
    static let PREFERENCE_KEY_QEMU_PATH = "qemuPath"
    static let PREFERENCE_KEY_USE_BUNDLED_QEMU = "useBundledQemu"
    static let PREFERENCE_KEY_VMNET_NETWORKS = "vmnetNetworks"
    static let PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS = "trustedQemuCommands"
    // On by default: `defaults write <bundle id> shareHostSensors -bool NO` stops sharing the sensors of the Mac. The bundle id of
    // the App Store flavor is it.valedev.MacMulator.appstore
    static let PREFERENCE_KEY_SHARE_HOST_SENSORS = "shareHostSensors"
    static let PREFERENCE_KEY_VM_TOOLBAR_MODE = "vmToolbarMode"
    static let PREFERENCE_KEY_VM_TOOLBAR_HIDDEN = "vmToolbarHidden"

    static let APP_STATE_FILE = ".macmulator.plist"
    static let MACMULATOR_TOOLS = "MacMulator Tools"
    static let MACMULATOR_TOOLS_IMAGE = "macmulator-tools.iso"
    static let MACMULATOR_TOOLS_ARCHIVE = "macmulator-tools.iso.zip"
    static let MACMULATOR_TOOLS_LINUX_IMAGE = "macmulator-tools-linux.iso"
    static let MACMULATOR_TOOLS_LINUX_ARCHIVE = "macmulator-tools-linux.iso.zip"
    static let MACMULATOR_TOOLS_MACOS_IMAGE = "macmulator-tools-macos.img"
    static let MACMULATOR_TOOLS_MACOS_ARCHIVE = "macmulator-tools-macos.img.zip"
    // Where the installers of MacMulator Tools write their version in the guest. The Windows installer is 32 bit: on
    // 64 bit Windows its Program Files folder is the x86 one
    static let MACMULATOR_TOOLS_VERSION_FILES_LINUX = ["/usr/local/share/macmulator-tools/VERSION"]
    // Apple VMs have no guest agent: the tools answer with their version on this vsock port ("MM")
    static let MACMULATOR_TOOLS_VSOCK_PORT: UInt32 = 0x4D4D
    // Apple VMs get the sensors of the Mac (battery and, in the Enthusiast flavor, temperatures and fans) on this vsock
    // port ("MS"), when the tools of the guest listen on it
    static let MACMULATOR_SENSORS_VSOCK_PORT: UInt32 = 0x4D53
    // Qemu VMs get them on this virtio serial port: /dev/virtio-ports/<name> in Linux, /dev/cu.<name> in macOS.
    // macOS drops the devices whose name, with "tty." before it, is longer than 31 characters
    static let MACMULATOR_SENSORS_VIRTIO_PORT_NAME = "macmulator.sensors"
    static let MACMULATOR_TOOLS_VERSION_FILES_MACOS = ["/Library/Application Support/MacMulator Tools/VERSION"]
    static let MACMULATOR_TOOLS_VERSION_FILES_WINDOWS = ["C:\\Program Files (x86)\\MacMulator Tools\\VERSION", "C:\\Program Files\\MacMulator Tools\\VERSION"]

    static let VMNET_SHARED_SUBNET = "192.168.129.0/24"
    static let VMNET_HOST_ONLY_SUBNET = "192.168.128.0/24"
    static let VMNET_NEW_NETWORK_DEFAULT_SUBNET = "192.168.130.0/24"
    static let VMNET_ISOLATED_SUBNETS_RANGE = "192.168.192.0/18"
    static let VMNET_SUBNET_PREFIX_LENGTHS: ClosedRange<UInt32> = 8 ... 30
    static let VMNET_ISOLATED_SUBNET_PREFIX_LENGTH: UInt32 = 24
    static let VMNET_FIRST_RESERVED_HOST: UInt32 = 10
    static let ASSIGNABLE_HOST_PORTS: ClosedRange<Int32> = 1024 ... 65535
    static let VALID_PORTS: ClosedRange<Int32> = 1 ... 65535

    static let QEMU_VM = "qemu"
    static let APPLE_VM = "apple"
    static let QEMU_TEMPLATE_VM = "qemu-tpl"
    static let APPLE_TEMPLATE_VM = "apple-tpl"

    static let mainMenuSender = "MainMenu"
}
