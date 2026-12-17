//
//  SpiceUsbForwarder.swift
//  MacMulator
//

#if arch(arm64)
    import Cocoa
    import CocoaSpice

    @available(macOS 27.0, *)
    final class SpiceUsbForwarder: NSObject, CSUSBManagerDelegate, UsbPassthroughAttaching {
        private let usbManager: CSUSBManager
        private let virtualMachine: VirtualMachine
        private weak var window: NSWindow?
        private var connectedDevices: [UInt64: CSUSBDevice] = [:]
        private var pendingIDs: Set<UInt64> = []
        private var invalidated = false

        init(usbManager: CSUSBManager, virtualMachine: VirtualMachine, window: NSWindow?) {
            self.usbManager = usbManager
            self.virtualMachine = virtualMachine
            self.window = window
            super.init()
            usbManager.delegate = self
        }

        func spiceUsbManager(_: CSUSBManager, deviceError error: String, for device: CSUSBDevice) {
            DispatchQueue.main.async {
                NSLog("USB redirection error for %@: %@", device.description, error)
                self.forget(device)
            }
        }

        func spiceUsbManager(_: CSUSBManager, deviceAttached _: CSUSBDevice) {
            // libusb and AccessoryAccess see a new device independently: whichever comes last finds the other one ready
            DispatchQueue.main.async {
                self.restoreSavedPassthroughDevices()
            }
        }

        func spiceUsbManager(_: CSUSBManager, deviceRemoved device: CSUSBDevice) {
            DispatchQueue.main.async {
                self.forget(device)
            }
        }

        func isPassthroughAttached(registryID: UInt64) -> Bool {
            connectedDevices[registryID] != nil
        }

        func attachPassthroughDevice(registryID: UInt64, silent: Bool) {
            guard !invalidated, connectedDevices[registryID] == nil, !pendingIDs.contains(registryID),
                  let candidate = UsbPassthroughManager.shared.candidates().first(where: { $0.registryID == registryID }) else { return }
            guard let device = usbDevice(for: candidate) else {
                report(String(format: NSLocalizedString("SpiceUsbForwarder.deviceNotFound", comment: ""), candidate.name), silent: silent)
                return
            }
            var reason: NSString?
            guard usbManager.canRedirectUsbDevice(device, errorMessage: &reason) else {
                report(String(format: NSLocalizedString("SpiceUsbForwarder.cannotRedirect", comment: ""), candidate.name, (reason as String?) ?? ""), silent: silent)
                return
            }
            pendingIDs.insert(registryID)
            usbManager.connectUsbDevice(device) { error in
                DispatchQueue.main.async {
                    self.pendingIDs.remove(registryID)
                    guard !self.invalidated else { return }
                    if let error {
                        NSLog("USB redirection of %@ failed: %@", candidate.name, error.localizedDescription)
                        self.report(String(format: NSLocalizedString("SpiceUsbForwarder.cannotRedirect", comment: ""), candidate.name, error.localizedDescription), silent: silent)
                    } else {
                        self.connectedDevices[registryID] = device
                    }
                    self.notifyChange()
                }
            }
        }

        func detachPassthroughDevice(registryID: UInt64) {
            guard let device = connectedDevices[registryID] else { return }
            usbManager.disconnectUsbDevice(device) { error in
                DispatchQueue.main.async {
                    if let error {
                        NSLog("USB redirection stop failed: %@", error.localizedDescription)
                    }
                    self.connectedDevices.removeValue(forKey: registryID)
                    self.notifyChange()
                }
            }
        }

        func restoreSavedPassthroughDevices() {
            guard !invalidated, let saved = virtualMachine.usbPassthroughDevices, !saved.isEmpty else { return }
            let candidates = UsbPassthroughManager.shared.candidates()
            let isBusy: (UsbPassthroughCandidate) -> Bool = { self.isPassthroughAttached(registryID: $0.registryID) || self.pendingIDs.contains($0.registryID) }
            var remaining = candidates.filter { !isBusy($0) }
            var missing = saved
            for candidate in candidates where isBusy(candidate) {
                if let index = missing.firstIndex(of: candidate.key) {
                    missing.remove(at: index)
                }
            }
            for key in missing {
                guard let index = remaining.firstIndex(where: { $0.key == key }) else { continue }
                let candidate = remaining.remove(at: index)
                // libusb may not have enumerated it yet: deviceAttached tries again
                if usbDevice(for: candidate) != nil {
                    attachPassthroughDevice(registryID: candidate.registryID, silent: true)
                }
            }
        }

        func passthroughAccessoryRemoved(registryID: UInt64) {
            pendingIDs.remove(registryID)
            if connectedDevices.removeValue(forKey: registryID) != nil {
                notifyChange()
            }
        }

        func invalidate() {
            invalidated = true
            usbManager.delegate = nil
            connectedDevices.removeAll()
            pendingIDs.removeAll()
            notifyChange()
        }

        private func usbDevice(for candidate: UsbPassthroughCandidate) -> CSUSBDevice? {
            // Only devices granted to MacMulator (AccessoryAccess) are redirected, as for Apple VMs: libusb lists every device of the Mac
            guard let busNumber = candidate.busNumber, let portNumber = candidate.portNumber else { return nil }
            // Bus and port first: reading the IDs makes libusb open the device
            return usbManager.usbDevices.first {
                $0.usbBusNumber == busNumber && $0.usbPortNumber == portNumber && $0.usbVendorId == Int(candidate.vendorID) && $0.usbProductId == Int(candidate.productID)
            }
        }

        private func forget(_ device: CSUSBDevice) {
            let before = connectedDevices.count
            connectedDevices = connectedDevices.filter { !$0.value.isEqual(to: device) }
            if connectedDevices.count != before {
                notifyChange()
            }
        }

        private func report(_ message: String, silent: Bool) {
            NSLog("%@", message)
            if !silent {
                Utils.showAlert(window: window, style: NSAlert.Style.critical, message: message, virtualMachine: nil)
            }
        }

        private func notifyChange() {
            NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
        }
    }
#endif
