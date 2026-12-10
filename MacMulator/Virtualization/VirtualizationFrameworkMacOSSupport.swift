//
//  VirtualizationFrameworkMacOSSupport.swift
//  MacMulator
//
//  Created by Vale on 17/09/22.
//

import Foundation
import Virtualization

@available(macOS 12.0, *)
class VirtualizationFrameworkMacOSSupport: VirtualizationFrameworkSupport {
    #if arch(arm64)
        static func createMacOSVirtualMachineData(vm: VirtualMachine, restoreImage: VZMacOSRestoreImage) throws {
            guard let macOSConfiguration = restoreImage.mostFeaturefulSupportedConfiguration, macOSConfiguration.hardwareModel.isSupported else {
                throw VirtualizationFrameworkError.restoreImageUnsupported
            }

            _ = try createMacPlatformConfiguration(vm: vm, macOSConfiguration: macOSConfiguration)
        }

        static func decodeMacOSVirtualMachine(vm: VirtualMachine) throws -> VZVirtualMachine {
            let configuration = try setupMacOSVirtualMachine(vm: vm)

            let virtualMachine = VZVirtualMachine(configuration: configuration, queue: .main)
            return virtualMachine
        }
    #endif

    #if arch(arm64)
        private static func setupMacOSVirtualMachine(vm: VirtualMachine) throws -> VZVirtualMachineConfiguration {
            guard let mainDrive = Utils.findMainDrive(vm.drives) else {
                throw VirtualizationFrameworkError.mainDriveNotFound
            }

            let virtualMachineConfiguration = VZVirtualMachineConfiguration()
            virtualMachineConfiguration.platform = try createMacPlatformConfiguration(vm: vm, macOSConfiguration: nil)
            virtualMachineConfiguration.cpuCount = vm.cpus
            virtualMachineConfiguration.memorySize = UInt64(vm.memory) * (1024 * 1024)
            virtualMachineConfiguration.bootLoader = MacOSVirtualMachineConfigurationHelper.createBootLoader()

            let resolution = Utils.getResolutionElements(vm.displayResolution)
            if let mainScreen = NSScreen.main {
                virtualMachineConfiguration.graphicsDevices = [MacOSVirtualMachineConfigurationHelper.createGraphicsDeviceConfiguration(
                    witdh: Int(mainScreen.backingScaleFactor * CGFloat(resolution[0])),
                    height: Int(mainScreen.backingScaleFactor * CGFloat(resolution[1])),
                    ppi: Int(mainScreen.backingScaleFactor * 110)
                )]
            } else {
                virtualMachineConfiguration.graphicsDevices = [MacOSVirtualMachineConfigurationHelper.createGraphicsDeviceConfiguration(
                    witdh: resolution[0],
                    height: resolution[1],
                    ppi: 110
                )]
            }

            var disks: [VZStorageDeviceConfiguration] = []
            if #available(macOS 13.0, *) {
                for drive in vm.drives {
                    if drive.mediaType == QemuConstants.MEDIATYPE_USB {
                        try disks.append(LinuxVirtualMachineConfigurationHelper.createUSBMassStorageDeviceConfiguration(drive.path))
                    }
                }
            }
            try disks.append(MacOSVirtualMachineConfigurationHelper.createBlockDeviceConfiguration(drive: mainDrive))

            virtualMachineConfiguration.storageDevices = disks
            if #available(macOS 13.0, *) {
                virtualMachineConfiguration.directorySharingDevices = createDirectorySharingDevices(vm: vm)
            }
            // MacMulator Tools report their version through it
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

            if !vm.isNetworkEnabled {
                virtualMachineConfiguration.networkDevices = []
            } else if let macAddress = vm.macAddress {
                virtualMachineConfiguration.networkDevices = [
                    MacOSVirtualMachineConfigurationHelper.createNetworkDeviceConfiguration(
                        vm: vm,
                        macAddress: macAddress,
                        device: vm.networkDevice ?? QemuConstants.ATTACHMENT_NAT,
                        phisicalDevice: selectedBridgedInterfaceIdentifier
                    ),
                ]
            } else {
                virtualMachineConfiguration.networkDevices = [
                    MacOSVirtualMachineConfigurationHelper.createNetworkDeviceConfiguration(
                        vm: vm,
                        macAddress: VZMACAddress.randomLocallyAdministered().string,
                        device: vm.networkDevice ?? QemuConstants.ATTACHMENT_NAT,
                        phisicalDevice: selectedBridgedInterfaceIdentifier
                    ),
                ]
            }

            virtualMachineConfiguration.pointingDevices = MacOSVirtualMachineConfigurationHelper.createPointingDeviceConfigurations(vm: vm)
            virtualMachineConfiguration.keyboards = [MacOSVirtualMachineConfigurationHelper.createKeyboardConfiguration(vm: vm)]
            virtualMachineConfiguration.audioDevices = [MacOSVirtualMachineConfigurationHelper.createAudioDeviceConfiguration()]
            if #available(macOS 13.0, *) {
                virtualMachineConfiguration.consoleDevices = [MacOSVirtualMachineConfigurationHelper.createSpiceAgentConsoleDeviceConfiguration()]
            }
            if #available(macOS 15.0, *) {
                virtualMachineConfiguration.usbControllers = [MacOSVirtualMachineConfigurationHelper.createUSBControllerConfiguration()]
            }

            try virtualMachineConfiguration.validate()
            if #available(macOS 14.0, *) {
                do {
                    try virtualMachineConfiguration.validateSaveRestoreSupport()
                    vm.pauseSupported = true
                } catch {
                    vm.pauseSupported = false
                }
            }

            return virtualMachineConfiguration
        }

        private static func createMacPlatformConfiguration(vm: VirtualMachine, macOSConfiguration: VZMacOSConfigurationRequirements?) throws -> VZMacPlatformConfiguration {
            let macPlatformConfiguration = VZMacPlatformConfiguration()
            let auxiliaryStorageURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkMacOSSupport.AUXILIARY_STORAGE_NAME + "-0")
            let machineIdentifierURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkMacOSSupport.MACHINE_IDENTIFIER_NAME + "-0")
            let hardwareModelURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkMacOSSupport.HARDWARE_MODEL_NAME + "-0")

            if let macOSConfiguration {
                // Create resources using provided configuration

                macPlatformConfiguration.auxiliaryStorage = try VZMacAuxiliaryStorage(creatingStorageAt: auxiliaryStorageURL, hardwareModel: macOSConfiguration.hardwareModel, options: [])
                macPlatformConfiguration.hardwareModel = macOSConfiguration.hardwareModel
                macPlatformConfiguration.machineIdentifier = VZMacMachineIdentifier()

                // Store the hardware model and machine identifier to disk so that we can retrieve them for subsequent boots.
                try macPlatformConfiguration.hardwareModel.dataRepresentation.write(to: hardwareModelURL)
                try macPlatformConfiguration.machineIdentifier.dataRepresentation.write(to: machineIdentifierURL)
            } else {
                // Decode resources from bundle

                guard FileManager.default.fileExists(atPath: auxiliaryStorageURL.path) else {
                    throw VirtualizationFrameworkError.vmFileUnreadable(fileName: auxiliaryStorageURL.lastPathComponent)
                }
                macPlatformConfiguration.auxiliaryStorage = VZMacAuxiliaryStorage(contentsOf: auxiliaryStorageURL)

                guard let hardwareModelData = try? Data(contentsOf: hardwareModelURL), let hardwareModel = VZMacHardwareModel(dataRepresentation: hardwareModelData) else {
                    throw VirtualizationFrameworkError.vmFileUnreadable(fileName: hardwareModelURL.lastPathComponent)
                }
                macPlatformConfiguration.hardwareModel = hardwareModel

                guard let machineIdentifierData = try? Data(contentsOf: machineIdentifierURL), let machineIdentifier = VZMacMachineIdentifier(dataRepresentation: machineIdentifierData) else {
                    throw VirtualizationFrameworkError.vmFileUnreadable(fileName: machineIdentifierURL.lastPathComponent)
                }
                macPlatformConfiguration.machineIdentifier = machineIdentifier
            }

            return macPlatformConfiguration
        }
    #endif
}
