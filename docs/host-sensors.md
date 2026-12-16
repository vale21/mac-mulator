# Sensors of the Mac in the VMs

MacMulator sends the sensors of the Mac to the running VMs: battery, and, in the Enthusiast flavor, temperatures and
fans. It is on by default, as the guest only gets them if its MacMulator Tools listen for them, and it has no UI, by
design. To turn it off:

```sh
defaults write it.valedev.MacMulator shareHostSensors -bool NO
```

The App Store flavor has its own bundle identifier, so its preference is in another domain:

```sh
defaults write it.valedev.MacMulator.appstore shareHostSensors -bool NO
```

Restart the VM after changing it. Guests: Linux (Apple and Qemu VMs), macOS (Apple VMs, and Intel macOS Qemu VMs) and Windows 10 and later (Qemu VMs). In Windows they are a file, a command, and the battery and the sensors in the notification area. In macOS Apple VMs they are only a file and a command, and the battery and the sensors in the menu bar. In Intel macOS Qemu VMs the apps that read the SMC see temperatures and fans too.

## How it works

- **Host** (`HostSensors.swift`, `AppleSMCReader.swift`, `HostSensorsPublisher.swift`): every 5 seconds, and at once
  when the power source changes, a snapshot is written on a connection to the guest, which the publisher keeps open and
  opens again when the guest refuses it or closes it. The transport depends on the VM:
  - Apple VMs: vsock port 19795 (`MACMULATOR_SENSORS_VSOCK_PORT`, "MS").
  - Qemu VMs: a virtio serial port named `macmulator.sensors` (`-chardev socket,id=sensors0` and
    `virtserialport`, next to the one of the guest agent), on a unix socket that MacMulator connects to. In Linux,
    Windows and Intel macOS VMs (Monterey and later, as the tools), on any network, without a custom Qemu command, and while the sharing is on when the VM starts.
- **Battery**: IOPowerSources, plus `AppleSmartBattery` of the registry for cycles and temperature. Allowed in the
  sandbox, so it is in both flavors.
- **Temperatures and fans**: AppleSMC, through its undocumented user client. The keys are listed at the start (`T*` of
  type `flt `/`sp78`, `FNum`, `F<n>Ac|Mn|Mx`) and the Mac model decides which exist. Only in the Enthusiast flavor
  (`#if ENTHUSIAST`): the sandbox does not allow to open `AppleSMC`.
- **Temperatures of Apple silicon Macs**: their SMC keys are dozens, with no known meaning (`TC10`, `TD00`, `TPD0`...),
  while the cores and the GPU are HID services with a name of their own (`pACC MTR Temp Sensor2`, `GPU MTR Temp
  Sensor1`, `NAND CH0 temp`...), which `HIDTemperatureReader.swift` reads through `IOHIDEventSystemClient`, a private
  API of IOKit: only in the Enthusiast flavor. Intel Macs have none.
- **Protocol**: text, `macmulator-sensors 1`, then `key=value` lines (`battery.percent`, `battery.state`, `ac.online`,
  `temp.TC0P`, `sensor.0.name`, `sensor.0.celsius`, `fan.0.rpm`, ...), then an empty line. Values only have letters,
  digits, `.`, `_` and `-`, which the guests check: the HID names have `_` for their spaces. See
  `HostSensorsSnapshot.serialized()`. The Linux guest and the SMC plugin of Intel guests only use `temp.*`.
- **Linux guest** (`guest-tools/linux/install.sh`, `install_sensors_tools`): `/usr/local/libexec/macmulator-sensors`
  keeps the last snapshot in `/run/macmulator-host-sensors` and sets a virtual battery that desktops show as a real one.
  `macmulator-sensors` shows the file with readable names. When the connection ends, or no snapshot came for 30
  seconds, the file goes away, the virtual supplies go back to AC power without battery, and the hwmon device is
  removed. In Apple VMs a systemd socket on `vsock::19795` runs the
  script for the connection; in Qemu VMs `macmulator-sensors-port.service` gives it
  `/dev/virtio-ports/macmulator.sensors`, and tries again every 2 seconds, as a port that the host has not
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

- **macOS** (`guest-tools/macos/agent/macmulator-sensors-agent.c`, in Install.pkg): a launchd daemon keeps the last
  snapshot in `/var/run/macmulator-host-sensors`, and `macmulator-sensors` shows it. In Apple VMs (`hw.model`
  `VirtualMac*`) it listens on vsock port 19795; in Qemu VMs it reads the virtio serial port, which
  `AppleVirtIOConsole` shows as `/dev/cu.macmulator.sensors`. `MacMulator Battery.app`
  (`guest-tools/macos/battery`), started at login, shows the battery in the menu bar, and hides when macOS has a battery
  of its own. In Apple VMs of the Enthusiast flavor, `MacMulator Sensors.app` (`guest-tools/macos/sensors`) shows the
  temperatures and the fans there too, and `MacMulator Tools.app` shows again either of them when the user hid it. In Qemu VMs `postinstall` removes the launchd jobs of the SPICE agent, not tried there, and of the tools
  agent.
  - In Apple VMs, in both flavors, this is all: macOS only believes in a battery of its kernel, and the apps that show
    temperatures and fans read the SMC, which is there too. `IOPSCreatePowerSource` of IOKit, which is private, makes a
    battery without the kernel, but macOS still thinks that the VM is on AC and recommends to service the battery: tried in a Qemu VM,
    and removed. The Enthusiast flavor can do better in Intel Qemu VMs, where OpenCore loads a plugin in the kernel:
  - Temperatures and fans, in Intel Qemu VMs with macOS Monterey or later (so only in the Enthusiast flavor, the only one
    with OpenCore): the agent (`agent/smc-sensors.c`) gives them to `SMCMacMulator.kext` (`opencore/SMCMacMulator`), a
    plugin of VirtualSMC in the OpenCore image, that shows them as read-only SMC keys (`TC0P`, `F0Ac`, ...) to the apps
    that read the SMC. The keys are the ones of the Mac, with the same names. Only root can give values to the plugin, it
    only takes `T***`, `FNum` and `F<n>Ac|Mn|Mx`, and temperatures and speeds go to 0 after 30 seconds without data.
    VirtualSMC does not allow to add keys later, so the ones of the first snapshot stay until the VM restarts.
  - VirtualSMC turns itself off when it finds the SMC of Qemu ("disabling itself due to multiple devices present"), so
    these VMs are started without `isa-applesmc` (`Utils.isVirtualSMCUsed`). Older guests, and VMs with a custom Qemu
    command that has it, keep the SMC of Qemu and get no keys.
  - Tried in a copy of a Sequoia VM: it starts up to the login window, and in its Recovery `smcread` reads the values
    given to the agent. Not tried: other versions of macOS, and the apps that show the sensors.
  - The battery, in the same VMs: the agent (`smc_battery_update`) gives it to the plugin, which emulates an SMBus
    controller with a battery (`opencore/SMCMacMulator/Battery.cpp`, after SMCBatteryManager of VirtualSMC). The driver of
    Apple finds it and makes the `AppleSmartBattery` service, that `powerd`, System Information and System Settings read.
    It appears when the first snapshot with a battery arrives, so never on a desktop Mac. Without data for 60 seconds it
    stays with its last charge, on AC. `MacMulator Battery.app` hides.
    - macOS shows more than the capacity says over 20% (95% is already 100%), so the agent sends less to make the VM show
      the percentage of the Mac. Measured in Sequoia: other versions may be off by up to 5 points.
    - A Qemu VM does not wake up from sleep with the keyboard or the mouse, so on battery the agent keeps it from sleeping
      when idle, and never sends less than 5%: at a critical level macOS would put it to sleep.
    - macOS shows the remaining time about 2 minutes after the power source changes, as in a real Mac.
    - System Settings shows Battery instead of Energy, and `pmset` a "Battery Power" profile, only on a portable Mac:
      `IOPSPowerSourceSupported` wants `system-type` 2 at the root of the device tree, which boot.efi takes from the PM
      profile of the ACPI FADT, "unspecified" in Qemu. The plugin sets it when it makes the battery. System Settings
      decides once per login, so the battery has to be there before it (the agent starts at boot).
      With Apple paravirtualized graphics (apple-gfx-pci) the Battery pane crashes in Metal, not in the battery:
      `AppleParavirtGPUMetal` gives no GPU slice to the binary archives of RenderBox in Intel guests
      (`+[MTLLoader sliceIDForDevice:...]`), and SwiftUI aborts. RenderBox skips them with `RBUseBinaryArchive` = NO
      in the global preferences, read when `RBAllowDebuggingDefaults` is set there too (or with the environment
      variable `RB_USE_BINARY_ARCHIVE=0`, which `launchctl setenv` does not bring to the pane): MacMulator Battery
      sets both at login when the GPU has `MetalPluginName` AppleParavirtGPU…, and removes them without it. Tried
      by hand in a Sequoia VM: the pane opens.
    - Tried in the Recovery of a copy of a Sequoia VM, with `pmset` and `ioreg`.
- **Windows (Qemu VMs, Windows 10 and later)** (`guest-tools/windows/sensors`, in the MacMulator Tools installer, built
  for x86, x64 and ARM64 with `zig cc`): the `MacMulatorSensors` service reads the virtio serial port, which the
  virtio-win serial driver shows as `\\.\Global\macmulator.sensors`, opens it again every 2 seconds when the reads
  end, and keeps the last snapshot in `%ProgramData%\MacMulator Tools\host-sensors` (only SYSTEM and the administrators
  can write in the folder; if a user made it first, or it is a link, nothing is published). `macmulator-sensors` (copied to `C:\Windows`, so on the PATH) shows it as in the other
  guests. `macmulator-tray.exe`, started at logon by the `Run` key of HKLM, shows the battery and, when MacMulator sends
  them, the temperatures and the fans in the notification area, with their details in the menu of each icon. The battery
  icon hides when Windows has a battery of its own. "Hide" in a menu hides that icon, and MacMulator Tools
  (`MacMulator Tools.exe`, in the Start menu) shows it again, as MacMulator Tools.app in macOS: a window with a switch
  for each icon, dimmed with the reason where it is of no use. The programs have the icon of MacMulator Tools.app,
  made an `.ico` by `guest-tools/windows/icon/make-ico.swift`.
  - A battery of Windows is not possible: Windows only believes in the batteries of its kernel, either a battery
    miniclass driver (which has to be signed by Microsoft, and built with the WDK on Windows) or an ACPI control method
    battery (`PNP0C0A`, whose `_BST` would have to read values that MacMulator changes while the VM runs: the Qemu of
    Homebrew and of UTM have no ACPI battery and, on macOS, no ivshmem, the only ways to get them there). The
    temperatures and fans have no system-wide place either: the apps that show them read the hardware.
  - Tried in a Windows VM: the battery in the notification area and `macmulator-sensors`.
