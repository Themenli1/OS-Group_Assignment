[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet(1, 2, 4)]
    [int]$Vcpus,

    [string]$VmxPath = "D:\Nguyen Hoang Son\Documents\Virtual Machines\OS\OS.vmx",

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $VmxPath)) {
    Write-Error "VMX file not found: $VmxPath"
    exit 1
}

$vmDir = Split-Path -Path $VmxPath -Parent
$vmrunPath = "C:\Program Files\VMware\VMware Workstation\vmrun.exe"

# 1. Safety check: make sure VM is powered off (not running or suspended/locked)
if (Test-Path -LiteralPath $vmrunPath) {
    $runningList = & $vmrunPath list 2>&1
    $normTarget = [System.IO.Path]::GetFullPath($VmxPath).ToLowerInvariant()
    foreach ($line in $runningList) {
        $trimmed = $line.ToString().Trim()
        if ($trimmed -and ($trimmed -notmatch '^Total running VMs:')) {
            try {
                if ([System.IO.Path]::GetFullPath($trimmed).ToLowerInvariant() -eq $normTarget) {
                    Write-Error "VM is currently RUNNING ($VmxPath). Run 'sudo poweroff' inside Ubuntu first!"
                    exit 1
                }
            } catch { }
        }
    }
}

$lockItems = Get-ChildItem -LiteralPath $vmDir -Filter "*.lck" -ErrorAction SilentlyContinue
if ($lockItems) {
    Write-Error "VMware lock folder (*.lck) detected in '$vmDir'. Ensure the VM is completely powered off (not suspended) and VMware releases locks."
    exit 1
}

# 2. Read VMX content
$rawLines = [System.IO.File]::ReadAllLines($VmxPath, [System.Text.UTF8Encoding]::new($false))
$curNumVcpus = ($rawLines | Where-Object { $_ -match '^numvcpus\s*=' } | Select-Object -First 1)
$curCores = ($rawLines | Where-Object { $_ -match '^cpuid\.coresPerSocket\s*=' } | Select-Object -First 1)
$curMem = ($rawLines | Where-Object { $_ -match '^memsize\s*=' } | Select-Object -First 1)
$curState = ($rawLines | Where-Object { $_ -match '^checkpoint\.vmState\s*=' } | Select-Object -First 1)

if ($curState -and ($curState -notmatch '^checkpoint\.vmState\s*=\s*""$')) {
    Write-Error "VM appears to be SUSPENDED ($curState). Resume and run 'sudo poweroff' cleanly before changing vCPUs."
    exit 1
}

if ($curMem -and ($curMem -notmatch '=\s*"6144"$')) {
    Write-Warning "Fixed RAM rule check: expected memsize = `"6144`", found '$curMem'. Keep RAM fixed across all runs!"
}

Write-Output "Target VMX : $VmxPath"
Write-Output "Current    : $curNumVcpus | $curCores | $curMem"
Write-Output "Requested  : numvcpus = `"$Vcpus`" | cpuid.coresPerSocket = `"1`" | $curMem"

if ($DryRun) {
    Write-Output "[DRY-RUN] No changes written to $VmxPath."
    exit 0
}

# 3. Create one-time backup before first modification
$backupPath = "$VmxPath.bak"
if (-not (Test-Path -LiteralPath $backupPath)) {
    Copy-Item -LiteralPath $VmxPath -Destination $backupPath -Force
    Write-Output "Created backup: $backupPath"
}

$updatedLines = New-Object System.Collections.Generic.List[string]
$foundNumVcpus = $false
$foundCores = $false

foreach ($line in $rawLines) {
    if ($line -match '^numvcpus\s*=') {
        $updatedLines.Add("numvcpus = `"$Vcpus`"")
        $foundNumVcpus = $true
    }
    elseif ($line -match '^cpuid\.coresPerSocket\s*=') {
        $updatedLines.Add('cpuid.coresPerSocket = "1"')
        $foundCores = $true
    }
    else {
        $updatedLines.Add($line)
    }
}

if (-not $foundNumVcpus) {
    $updatedLines.Add("numvcpus = `"$Vcpus`"")
}
if (-not $foundCores) {
    $updatedLines.Add('cpuid.coresPerSocket = "1"')
}

[System.IO.File]::WriteAllLines($VmxPath, $updatedLines, [System.Text.UTF8Encoding]::new($false))
Write-Output "[UPDATED] Verified lines in ${VmxPath}:"
Select-String -LiteralPath $VmxPath -Pattern '^(numvcpus|cpuid\.coresPerSocket|memsize)\s*=' | ForEach-Object {
    Write-Output ("  " + $_.Line)
}
