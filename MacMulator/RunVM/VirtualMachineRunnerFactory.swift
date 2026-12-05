//
//  VirtualMachineRunnerFactory.swift
//  MacMulator
//
//  Created by Vale on 10/04/22.
//

import Foundation

class VirtualMachineRunnerFactory {
    func create(vm: VirtualMachine) -> VirtualMachineRunner {
        if vm.type == MacMulatorConstants.APPLE_VM {
            return VirtualizationFrameworkVirtualMachineRunner(virtualMachine: vm)
        }

        return QemuRunner(virtualMachine: vm)
    }
}
