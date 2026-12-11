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

Restart the VM after changing it. Guests: Linux, in Apple VMs and in Qemu VMs, for now.

## How it works

- **Host** (`HostSensors.swift`, `AppleSMCReader.swift`, `HostSensorsPublisher.swift`): every 5 seconds, and at once
  when the power source changes, a snapshot is written on a connection to the guest, which the publisher keeps open and
  opens again when the guest refuses it or closes it. The transport depends on the VM:
  - Apple VMs: vsock port 19795 (`MACMULATOR_SENSORS_VSOCK_PORT`, "MS").
  - Qemu VMs: a virtio serial port named `it.valedev.macmulator.sensors` (`-chardev socket,id=sensors0` and
    `virtserialport`, next to the one of the guest agent), on a unix socket that MacMulator connects to. Only in Linux
    VMs with a guest agent and without a custom Qemu command, and while the sharing is on.
- **Battery**: IOPowerSources, plus `AppleSmartBattery` of the registry for cycles and temperature. Allowed in the
  sandbox, so it is in both flavors.
- **Temperatures and fans**: AppleSMC, through its undocumented user client. The keys are listed at the start (`T*` of
  type `flt `/`sp78`, `FNum`, `F<n>Ac|Mn|Mx`) and the Mac model decides which exist. Only in the Enthusiast flavor
  (`#if ENTHUSIAST`): the sandbox does not allow to open `AppleSMC`.
- **Protocol**: text, `macmulator-sensors 1`, then `key=value` lines (`battery.percent`, `battery.state`, `ac.online`,
  `temp.TC0P`, `fan.0.rpm`, ...), then an empty line. See `HostSensorsSnapshot.serialized()`.
- **Linux guest** (`guest-tools/linux/install.sh`, `install_sensors_tools`): `/usr/local/libexec/macmulator-sensors`
  keeps the last snapshot in `/run/macmulator-host-sensors` and sets a virtual battery that desktops show as a real one.
  `macmulator-sensors` shows the file with readable names. In Apple VMs a systemd socket on `vsock::19795` runs the
  script for the connection; in Qemu VMs `macmulator-sensors-port.service` gives it
  `/dev/virtio-ports/it.valedev.macmulator.sensors`, and tries again every 2 seconds, as a port that the host has not
  opened reads as an end of file. In Qemu VMs the tools are only set up if the port is there when `install.sh` runs.
  The battery is the `macmulator_power` kernel module (`guest-tools/linux/dkms`, `macmulator_ac` and
  `macmulator_battery` in `/sys/class/power_supply`), which `install.sh` builds with DKMS: the kernel's `test_power`
  would do the same, but distributions rarely enable it (Debian does not). It needs the headers of the kernel and a
  compiler, which `install.sh` installs. The same module has an hwmon device, `macmulator` (`sensors` shows it as
  `macmulator-isa-0000`), with the temperatures and fans, which lm-sensors, psensor and the desktops read: the script
  writes them to its `hwmon_sensors` parameter, one sensor per line (`t|<label>|<millidegrees>`,
  `f|<label>|<rpm>|<min>|<max>`). At most 64 temperatures and 8 fans, so that the text fits in one write of sysfs. hwmon
  only decides which channels exist when it registers a device, so the module registers it at the first snapshot that
  has sensors, and again when the sensors change. No thermal zone: the kernel would act on the trip points.

## What the other guests need

- **macOS (Apple VMs)**: `macmulator-tools-agent` already listens on vsock, so it needs a second listener on 19795 (or
  a second agent) that writes the snapshot where an app can read it. macOS has no way to create a virtual battery or
  sensors for the system: `pmset`, the menu bar and Activity Monitor would not show it. Needs a small menu bar app or
  CLI in `Install.pkg`. Cannot be tested without a macOS VM.
- **Windows (QEMU VMs)**: the same virtio serial port as Linux, which only has to be added to the Windows VMs
  (`isHostSensorsSupported` only allows Linux). In the guest a service has to read it, as the virtio-win serial driver
  gives it as `\\.\Global\it.valedev.macmulator.sensors`. A real battery in Windows needs a virtual battery driver (a
  Windows kernel driver, signed), so the first step would be a service that exposes the data as a file or as WMI.

## Not done

UI (per VM or global setting), unit tests of the serializer, a test with a running VM, friendly names for the SMC keys.
