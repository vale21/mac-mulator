/*
 See LICENSE folder for this sample’s licensing information.

 Abstract:
 Helper that creates various configuration objects exposed in the `VZVirtualMachineConfiguration`.
 */

import Foundation
import Virtualization

#if arch(arm64)

    @available(macOS 12.0, *)
    class MacOSVirtualMachineConfigurationHelper {
        static func createBootLoader() -> VZMacOSBootLoader {
            VZMacOSBootLoader()
        }

        static func createGraphicsDeviceConfiguration(witdh: Int, height: Int, ppi: Int) -> VZMacGraphicsDeviceConfiguration {
            let graphicsConfiguration = VZMacGraphicsDeviceConfiguration()
            graphicsConfiguration.displays = [
                VZMacGraphicsDisplayConfiguration(widthInPixels: witdh, heightInPixels: height, pixelsPerInch: ppi),
            ]

            return graphicsConfiguration
        }

        static func createBlockDeviceConfiguration(drive: VirtualDrive) throws -> VZVirtioBlockDeviceConfiguration {
            do {
                let diskImageAttachment = try VirtualizationFrameworkDiskImageManager.createDiskAttachment(for: drive)
                return VZVirtioBlockDeviceConfiguration(attachment: diskImageAttachment)
            } catch {
                throw VirtualizationFrameworkError.driveUnavailable(path: drive.path, reason: error.localizedDescription)
            }
        }

        static func createNetworkDeviceConfiguration(vm: VirtualMachine, macAddress: String, device: String, phisicalDevice: String?) -> VZVirtioNetworkDeviceConfiguration {
            let networkDevice = VZVirtioNetworkDeviceConfiguration()

            var networkAttachment: VZNetworkDeviceAttachment?
            if device == QemuConstants.ATTACHMENT_BRIDGED {
                let interfaces = VZBridgedNetworkInterface.networkInterfaces
                if let interface = interfaces.first(where: { $0.identifier == phisicalDevice }) ?? interfaces.first {
                    networkAttachment = VZBridgedNetworkDeviceAttachment(interface: interface)
                }
            } else if device == QemuConstants.ATTACHMENT_VMNET {
                // Without its vmnet network the VM gets no attachment: falling back to NAT would give it more access than configured
                if #available(macOS 26.0, *) {
                    if let fileHandle = VmnetNetworkManager.shared.isolatedFileHandle(for: vm) {
                        networkAttachment = VZFileHandleNetworkDeviceAttachment(fileHandle: fileHandle)
                    } else if let network = VmnetNetworkManager.shared.network(for: vm) {
                        networkAttachment = VZVmnetNetworkDeviceAttachment(network: network)
                    }
                }
            } else {
                networkAttachment = VZNATNetworkDeviceAttachment()
            }

            networkDevice.attachment = networkAttachment
            networkDevice.macAddress = VZMACAddress(string: macAddress) ?? VZMACAddress.randomLocallyAdministered()
            return networkDevice
        }

        static func createPointingDeviceConfigurations(vm: VirtualMachine) -> [VZPointingDeviceConfiguration] {
            if #available(macOS 13.0, *), Utils.isTrackpadSupported(vm) {
                [VZMacTrackpadConfiguration()]
            } else {
                [VZUSBScreenCoordinatePointingDeviceConfiguration()]
            }
        }

        static func createKeyboardConfiguration(vm: VirtualMachine) -> VZKeyboardConfiguration {
            if #available(macOS 14.0, *), Utils.isMacKeyboardSupported(vm) {
                VZMacKeyboardConfiguration()
            } else {
                VZUSBKeyboardConfiguration()
            }
        }

        static func createAudioDeviceConfiguration() -> VZVirtioSoundDeviceConfiguration {
            let audioConfiguration = VZVirtioSoundDeviceConfiguration()

            let inputStream = VZVirtioSoundDeviceInputStreamConfiguration()
            inputStream.source = VZHostAudioInputStreamSource()

            let outputStream = VZVirtioSoundDeviceOutputStreamConfiguration()
            outputStream.sink = VZHostAudioOutputStreamSink()

            audioConfiguration.streams = [inputStream, outputStream]
            return audioConfiguration
        }

        @available(macOS 13.0, *)
        static func createSpiceAgentConsoleDeviceConfiguration() -> VZVirtioConsoleDeviceConfiguration {
            let consoleDevice = VZVirtioConsoleDeviceConfiguration()

            let spiceAgentPort = VZVirtioConsolePortConfiguration()
            spiceAgentPort.name = VZSpiceAgentPortAttachment.spiceAgentPortName
            let spice = VZSpiceAgentPortAttachment()
            spice.sharesClipboard = true
            spiceAgentPort.attachment = spice
            consoleDevice.ports[0] = spiceAgentPort

            return consoleDevice
        }

        @available(macOS 15.0, *)
        static func createUSBControllerConfiguration() -> VZUSBControllerConfiguration {
            VZXHCIControllerConfiguration()
        }
    }

#endif
