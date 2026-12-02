[CmdletBinding()]
param(
    [string]$OutPath = "",
    [string]$VmxPath = "D:\Nguyen Hoang Son\Documents\Virtual Machines\OS\OS.vmx"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not $OutPath) {
    $OutPath = Join-Path $PSScriptRoot "raw_data\host_specs.txt"
}

$outDir = Split-Path -Path $OutPath -Parent
if (-not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("============================================================")
$lines.Add("Lab 4 - Member 3 Host & VM Baseline Info")
$lines.Add("Timestamp: " + (Get-Date -Format "o"))
$lines.Add("============================================================")

$lines.Add("")
$lines.Add("=== CPU (Win32_Processor) ===")
$cpus = Get-CimInstance Win32_Processor
foreach ($c in $cpus) {
    $lines.Add("Name                      : $($c.Name)")
    $lines.Add("NumberOfCores             : $($c.NumberOfCores)")
    $lines.Add("NumberOfLogicalProcessors : $($c.NumberOfLogicalProcessors)")
    $lines.Add("MaxClockSpeed (MHz)       : $($c.MaxClockSpeed)")
    $lines.Add("VirtualizationFirmware    : $($c.VirtualizationFirmwareEnabled)")
}

$lines.Add("")
$lines.Add("=== OS & Memory (Win32_OperatingSystem) ===")
$os = Get-CimInstance Win32_OperatingSystem
$totalRamGb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
$freeRamGb = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
$lines.Add("Caption         : $($os.Caption)")
$lines.Add("Version         : $($os.Version)")
$lines.Add("Total RAM (GB)  : $totalRamGb")
$lines.Add("Free RAM (GB)   : $freeRamGb")

$lines.Add("")
$lines.Add("=== Power & Battery ===")
$batteries = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
if ($batteries) {
    foreach ($b in $batteries) {
        $acState = if ($b.BatteryStatus -eq 2) { "AC Online / Charging (2)" } else { "Status=$($b.BatteryStatus)" }
        $lines.Add("Battery: $($b.Name) | $acState | ChargeRemaining=$($b.EstimatedChargeRemaining)%")
    }
} else {
    $lines.Add("No battery detected (Desktop / AC).")
}
$powerScheme = (powercfg /getactivescheme 2>&1) -join "`n"
$lines.Add("Active Power Scheme: $powerScheme")

$lines.Add("")
$lines.Add("=== VMware Workstation ===")
$vmwareExe = "C:\Program Files\VMware\VMware Workstation\vmware.exe"
if (Test-Path -LiteralPath $vmwareExe) {
    $ver = (Get-Item -LiteralPath $vmwareExe).VersionInfo.ProductVersion
    $lines.Add("vmware.exe ProductVersion: $ver")
} else {
    $lines.Add("vmware.exe not found at default path.")
}

$lines.Add("")
$lines.Add("=== VM Config ($VmxPath) ===")
if (Test-Path -LiteralPath $VmxPath) {
    $patterns = @(
        '^displayName\s*=',
        '^guestOS\s*=',
        '^numvcpus\s*=',
        '^cpuid\.coresPerSocket\s*=',
        '^memsize\s*=',
        '^vcpu\.hotadd\s*=',
        '^guestInfo\.detailed\.data\s*='
    )
    $combinedPattern = ($patterns -join '|')
    Get-Content -LiteralPath $VmxPath | Where-Object { $_ -match $combinedPattern } | ForEach-Object {
        $lines.Add($_)
    }
} else {
    $lines.Add("[WARN] VMX file not found at $VmxPath")
}

[System.IO.File]::WriteAllLines($OutPath, $lines, [System.Text.UTF8Encoding]::new($false))
Write-Output "Host specs saved to: $OutPath"
