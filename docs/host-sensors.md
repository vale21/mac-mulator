# Sensors of the Mac in the VMs (proof of concept)

MacMulator can send the sensors of the Mac to a running Apple VM: battery, and, in the Enthusiast flavor, temperatures
and fans. It is on by default, as the guest only gets them if its MacMulator Tools listen for them, and it has no UI
yet. To turn it off:

```sh
defaults write it.valedev.MacMulator shareHostSensors -bool NO
```

The App Store flavor has its own bundle identifier, so its preference is in another domain:

```sh
defaults write it.valedev.MacMulator.appstore shareHostSensors -bool NO
```

Restart the VM after changing it. Guests: Linux (Apple VMs) only, for now.

## How it works

- **Host** (`HostSensors.swift`, `AppleSMCReader.swift`, `HostSensorsPublisher.swift`): every 5 seconds a snapshot is
  written on a vsock connection to port 19795 (`MACMULATOR_SENSORS_VSOCK_PORT`, "MS") of the guest, which the publisher
  keeps open and opens again when the guest refuses it or closes it.
- **Battery**: IOPowerSources, plus `AppleSmartBattery` of the registry for cycles and temperature. Allowed in the
  sandbox, so it is in both flavors.
- **Temperatures and fans**: AppleSMC, through its undocumented user client. The keys are listed at the start (`T*` of
  type `flt `/`sp78`, `FNum`, `F<n>Ac|Mn|Mx`) and the Mac model decides which exist. Only in the Enthusiast flavor
  (`#if ENTHUSIAST`): the sandbox does not allow to open `AppleSMC`.
- **Protocol**: text, `macmulator-sensors 1`, then `key=value` lines (`battery.percent`, `battery.state`, `ac.online`,
  `temp.TC0P`, `fan.0.rpm`, ...), then an empty line. See `HostSensorsSnapshot.serialized()`.
- **Linux guest** (`guest-tools/linux/install.sh`, `install_apple_vm_sensors`): a systemd socket on `vsock::19795`
  runs `/usr/local/libexec/macmulator-sensors`, which keeps the last snapshot in `/run/macmulator-host-sensors` and
  sets a virtual battery that desktops show as a real one. `macmulator-sensors` shows the file with readable names.
  The battery is the `macmulator_power` kernel module (`guest-tools/linux/dkms`, `macmulator_ac` and
  `macmulator_battery` in `/sys/class/power_supply`), which `install.sh` builds with DKMS: the kernel's `test_power`
  would do the same, but distributions rarely enable it (Debian does not). It needs the headers of the kernel and a
  compiler, which `install.sh` installs. Temperatures and fans are only in the file: Linux has no virtual hwmon device
  to put them in without a module of its own.

## What the other guests need

- **macOS (Apple VMs)**: `macmulator-tools-agent` already listens on vsock, so it needs a second listener on 19795 (or
  a second agent) that writes the snapshot where an app can read it. macOS has no way to create a virtual battery or
  sensors for the system: `pmset`, the menu bar and Activity Monitor would not show it. Needs a small menu bar app or
  CLI in `Install.pkg`. Cannot be tested without a macOS VM.
- **Windows (QEMU VMs)**: no vsock. The channel would be a virtio-serial port (`-chardev socket` plus
  `virtserialport`, as the QEMU guest agent has) with its own name, which is only in the Enthusiast flavor, as QEMU is.
  In the guest a service has to read it. A real battery in Windows needs a virtual battery driver (a Windows kernel
  driver, signed), so the first step would be a service that exposes the data as a file or as WMI.
- **QEMU Linux VMs**: same virtio-serial channel, same script as the Apple Linux VMs once it reads from the device.

## Not done

UI (per VM or global setting), unit tests of the serializer, a test with a running VM, friendly names for the SMC keys.
