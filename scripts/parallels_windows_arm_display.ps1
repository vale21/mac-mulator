# Runs inside a Windows on ARM guest of Parallels, as SYSTEM, while it boots on
# the virtio video adapter. Configures the Parallels display adapter
# (ACPI\PRL4005) with the prl_dd driver of Parallels Tools, so that Windows can
# boot on the Parallels video adapter. See scripts/parallels_windows_arm_display.sh.
#
# Prints one of:
#   RESULT=configured    the device is ready for the Parallels video adapter
#   RESULT=unregistered  Windows never saw the Parallels video adapter
#   RESULT=notools       the prl_dd driver of Parallels Tools is missing
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$displayClass = '{4d36e968-e325-11ce-bfc1-08002be10318}'
$enum = 'HKLM:\SYSTEM\CurrentControlSet\Enum\ACPI\PRL4005\0'
$classRoot = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$displayClass"

$package = Get-ChildItem C:\Windows\System32\DriverStore\FileRepository -Directory -Filter 'prl_dd.inf_arm64*' | Select-Object -First 1
if (-not $package) { 'RESULT=notools'; exit }
if (-not (Test-Path $enum)) { 'RESULT=unregistered'; exit }

$inf = Select-String -Path C:\Windows\INF\oem*.inf -Pattern 'prl_kmdd\.sys' -List | Select-Object -First 1
if (-not $inf) { 'RESULT=notools'; exit }

$device = Get-ItemProperty $enum
if ($device.Service -eq 'prl_dd' -and $device.Driver) { 'RESULT=configured'; exit }

$src = Join-Path $package.FullName 'arm64'
Copy-Item "$src\prl_kmdd.sys" C:\Windows\System32\drivers\prl_kmdd.sys -Force
foreach ($name in 'prl_umdd', 'prl_umdd10', 'prl_umdd12', 'prl_gldd') {
    Copy-Item "$src\$name.da6" "C:\Windows\System32\$name.dll" -Force
}

$service = 'HKLM:\SYSTEM\CurrentControlSet\Services\prl_dd'
New-Item $service -Force | Out-Null
New-ItemProperty $service Type -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service Start -Value 3 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service ErrorControl -Value 0 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service Group -Value 'Video' -PropertyType String -Force | Out-Null
New-ItemProperty $service ImagePath -Value '\SystemRoot\System32\drivers\prl_kmdd.sys' -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $service DisplayName -Value 'Parallels Display Adapter (WDDM)' -PropertyType String -Force | Out-Null

$used = Get-ChildItem $classRoot | Where-Object { $_.PSChildName -match '^\d{4}$' } | ForEach-Object { [int]$_.PSChildName }
$index = 0
while ($used -contains $index) { $index++ }
$classKeyName = '{0:D4}' -f $index
$classKey = "$classRoot\$classKeyName"
New-Item $classKey -Force | Out-Null

$strings = @{
    DriverDesc       = 'Parallels Display Adapter (WDDM)'
    ProviderName     = 'Parallels'
    InfPath          = $inf.Filename
    InfSection       = 'DDInstall64_6'
    InfSectionExt    = '.NTarm64'
    MatchingDeviceId = 'acpi\ven_prl&dev_4005'
}
foreach ($key in $strings.Keys) { New-ItemProperty $classKey $key -Value $strings[$key] -PropertyType String -Force | Out-Null }
$lists = @{
    InstalledDisplayDrivers = @('prl_umdd', 'prl_umdd10', 'prl_umdd10', 'prl_umdd12')
    UserModeDriverName      = @('prl_umdd.dll', 'prl_umdd10.dll', 'prl_umdd10.dll', 'prl_umdd12.dll')
    OpenGLDriverName        = @('prl_gldd.dll')
}
foreach ($key in $lists.Keys) { New-ItemProperty $classKey $key -Value $lists[$key] -PropertyType MultiString -Force | Out-Null }
$numbers = @{ VideoDebugLevel = 3; RemovableSources = 0xfffe; OpenGLVersion = 1; OpenGLFlags = 3 }
foreach ($key in $numbers.Keys) { New-ItemProperty $classKey $key -Value $numbers[$key] -PropertyType DWord -Force | Out-Null }

New-ItemProperty $enum Service -Value 'prl_dd' -PropertyType String -Force | Out-Null
New-ItemProperty $enum ClassGUID -Value $displayClass -PropertyType String -Force | Out-Null
New-ItemProperty $enum Class -Value 'Display' -PropertyType String -Force | Out-Null
New-ItemProperty $enum Driver -Value "$displayClass\$classKeyName" -PropertyType String -Force | Out-Null
New-ItemProperty $enum DeviceDesc -Value 'Parallels Display Adapter (WDDM)' -PropertyType String -Force | Out-Null
New-ItemProperty $enum Mfg -Value 'Parallels' -PropertyType String -Force | Out-Null
# 0x20 (CONFIGFLAG_REINSTALL) would make Windows wait for a user mode install that never runs
New-ItemProperty $enum ConfigFlags -Value 0 -PropertyType DWord -Force | Out-Null

'RESULT=configured'
