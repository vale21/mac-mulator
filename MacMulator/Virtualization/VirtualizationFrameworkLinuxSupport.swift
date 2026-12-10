//
//  VirtualizationFrameworkLinuxSupport.swift
//  MacMulator
//
//  Created by Vale on 17/09/22.
//

import Foundation
import Virtualization

@available(macOS 12.0, *)
class VirtualizationFrameworkLinuxSupport: VirtualizationFrameworkSupport {
    @available(macOS 13.0, *)
    static func createLinuxVirtualMachineData(vm: VirtualMachine) throws {
        _ = try createLinuxPlatformConfiguration(vm: vm, isInstalling: true)
        _ = try createLinuxBootloader(vm: vm, isInstalling: true)
    }

    @available(macOS 13.0, *)
    static func deleteLinuxVirtualMachineData(vm: VirtualMachine) {
        deleteLinuxPlatformConfiguration(vm: vm)
        deleteLinuxBootloader(vm: vm)
    }

    @available(macOS 13.0, *)
    static func decodeLinuxVirtualMachine(vm: VirtualMachine, installMedia: String, serialPort: VZSerialPortConfiguration? = nil) throws -> VZVirtualMachine {
        let configuration = try setupLinuxVirtualMachine(vm: vm, installMedia: installMedia, serialPort: serialPort)

        let virtualMachine = VZVirtualMachine(configuration: configuration, queue: .main)
        return virtualMachine
    }

    @available(macOS 13.0, *)
    private static func setupLinuxVirtualMachine(vm: VirtualMachine, installMedia _: String, serialPort: VZSerialPortConfiguration?) throws -> VZVirtualMachineConfiguration {
        guard let mainDrive = Utils.findMainDrive(vm.drives) else {
            throw VirtualizationFrameworkError.mainDriveNotFound
        }

        let virtualMachineConfiguration = VZVirtualMachineConfiguration()
        virtualMachineConfiguration.platform = try createLinuxPlatformConfiguration(vm: vm, isInstalling: false)
        virtualMachineConfiguration.cpuCount = vm.cpus
        virtualMachineConfiguration.memorySize = UInt64(vm.memory) * (1024 * 1024)
        virtualMachineConfiguration.bootLoader = try createLinuxBootloader(vm: vm, isInstalling: false)

        let resolution = Utils.getResolutionElements(vm.displayResolution)

        virtualMachineConfiguration.graphicsDevices = [LinuxVirtualMachineConfigurationHelper.createGraphicsDeviceConfiguration(
            witdh: resolution[0],
            height: resolution[1]
        )]

        var storageDevices: [VZStorageDeviceConfiguration] = try [LinuxVirtualMachineConfigurationHelper.createBlockDeviceConfiguration(drive: mainDrive)]
        // The cloud-init volume (written by the runner at start) comes after the main drive, so the main drive stays the first disk (vda)
        if Utils.isCloudInitSupported(vm), vm.provisioningInformation != nil,
           let cloudInitDevice = try? LinuxVirtualMachineConfigurationHelper.createCloudInitDeviceConfiguration(CloudInitVolume.path(for: vm))
        {
            storageDevices.append(cloudInitDevice)
        }
        virtualMachineConfiguration.storageDevices = storageDevices
        virtualMachineConfiguration.directorySharingDevices = createDirectorySharingDevices(vm: vm) + createRosettaDevices(vm: vm)
        virtualMachineConfiguration.socketDevices = [VZVirtioSocketDeviceConfiguration()]

        // Resolve bridged network interface identifier to pass as String?
        let selectedBridgedInterfaceIdentifier: String? = {
            // If a specific physical bridge device identifier is configured on the VM, try to find it
            if let desiredIdentifier = vm.physicalBridgeNetworkDevice, !desiredIdentifier.isEmpty {
                if let match = VZBridgedNetworkInterface.networkInterfaces.first(where: { $0.identifier == desiredIdentifier }) {
                    return match.identifier
                }
            }
            // Otherwise, if there are any interfaces, default to the first one's identifier for bridging
            return VZBridgedNetworkInterface.networkInterfaces.first?.identifier
        }()

        if vm.isNetworkEnabled {
            virtualMachineConfiguration.networkDevices = [
                LinuxVirtualMachineConfigurationHelper.createNetworkDeviceConfiguration(
                    vm: vm,
                    macAddress: vm.macAddress,
                    device: vm.networkDevice ?? QemuConstants.ATTACHMENT_NAT,
                    phisicalDevice: selectedBridgedInterfaceIdentifier
                ),
            ]
        } else {
            virtualMachineConfiguration.networkDevices = []
        }

        virtualMachineConfiguration.pointingDevices = [LinuxVirtualMachineConfigurationHelper.createPointingDeviceConfiguration()]
        virtualMachineConfiguration.keyboards = [LinuxVirtualMachineConfigurationHelper.createKeyboardConfiguration()]
        virtualMachineConfiguration.audioDevices = [LinuxVirtualMachineConfigurationHelper.createInputAudioDeviceConfiguration(), LinuxVirtualMachineConfigurationHelper.createOutputAudioDeviceConfiguration()]
        virtualMachineConfiguration.consoleDevices = [LinuxVirtualMachineConfigurationHelper.createSpiceAgentConsoleDeviceConfiguration()]
        if let serialPort {
            virtualMachineConfiguration.serialPorts = [serialPort]
        }

        if #available(macOS 15.0, *) {
            let usbController = LinuxVirtualMachineConfigurationHelper.createUSBControllerConfiguration()
            virtualMachineConfiguration.usbControllers = [usbController]
        }

        try virtualMachineConfiguration.validate()
        if #available(macOS 14.0, *) {
            #if arch(arm64)
                do {
                    try virtualMachineConfiguration.validateSaveRestoreSupport()
                    vm.pauseSupported = true
                } catch {
                    NSLog("VM Pause is not supported: " + error.localizedDescription)
                    vm.pauseSupported = false
                }
            #else
                vm.pauseSupported = false
            #endif
        }

        return virtualMachineConfiguration
    }

    @available(macOS 13.0, *)
    private static func createLinuxPlatformConfiguration(vm: VirtualMachine, isInstalling: Bool) throws -> VZGenericPlatformConfiguration {
        let linuxPlatformConfiguration = VZGenericPlatformConfiguration()

        let machineIdentifierURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkLinuxSupport.MACHINE_IDENTIFIER_NAME + "-0")

        if isInstalling {
            linuxPlatformConfiguration.machineIdentifier = VZGenericMachineIdentifier()
            try linuxPlatformConfiguration.machineIdentifier.dataRepresentation.write(to: machineIdentifierURL)
        } else {
            guard let machineIdentifierData = try? Data(contentsOf: machineIdentifierURL), let machineIdentifier = VZGenericMachineIdentifier(dataRepresentation: machineIdentifierData) else {
                throw VirtualizationFrameworkError.vmFileUnreadable(fileName: machineIdentifierURL.lastPathComponent)
            }
            linuxPlatformConfiguration.machineIdentifier = machineIdentifier
        }

        if #available(macOS 15.0, *), VZGenericPlatformConfiguration.isNestedVirtualizationSupported {
            linuxPlatformConfiguration.isNestedVirtualizationEnabled = true
        }

        return linuxPlatformConfiguration
    }

    @available(macOS 13.0, *)
    private static func createLinuxBootloader(vm: VirtualMachine, isInstalling: Bool) throws -> VZEFIBootLoader {
        let bootloader = VZEFIBootLoader()

        let efiVariableStorePath = vm.path + "/" + VirtualizationFrameworkLinuxSupport.EFI_VARIABLE_STORE_NAME + "-0"

        if isInstalling {
            bootloader.variableStore = try LinuxVirtualMachineConfigurationHelper.createEFIVariableStore(path: efiVariableStorePath)
        } else {
            if !FileManager.default.fileExists(atPath: efiVariableStorePath) {
                throw VirtualizationFrameworkError.vmFileUnreadable(fileName: (efiVariableStorePath as NSString).lastPathComponent)
            }

            bootloader.variableStore = VZEFIVariableStore(url: URL(fileURLWithPath: efiVariableStorePath))
        }

        return bootloader
    }

    @available(macOS 13.0, *)
    private static func deleteLinuxPlatformConfiguration(vm: VirtualMachine) {
        let machineIdentifierPath = vm.path + "/" + VirtualizationFrameworkLinuxSupport.MACHINE_IDENTIFIER_NAME + "-0"
        try? FileManager.default.removeItem(atPath: machineIdentifierPath)
    }

    @available(macOS 13.0, *)
    private static func deleteLinuxBootloader(vm: VirtualMachine) {
        let efiVariableStorePath = vm.path + "/" + VirtualizationFrameworkLinuxSupport.EFI_VARIABLE_STORE_NAME + "-0"
        try? FileManager.default.removeItem(atPath: efiVariableStorePath)
    }
}
