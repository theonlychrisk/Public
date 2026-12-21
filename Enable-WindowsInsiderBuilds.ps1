#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Enables Windows Insider builds and configures the desired Insider channel.

.EXAMPLE
    .\Enable-WindowsInsiderBuilds.ps1 -WhatIf

    Shows which registry values would be set and which services would be restarted.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Changelog:  v1.0 - Initial version
                v1.1 - Exit code on invalid choice, output style aligned, Get-Help fixed, -WhatIf support
                v1.2 - Script stops if a registry value cannot be set, failed service restart reported
                v1.3 - Preview builds are enabled with the registry value that Windows reads
#>

[CmdletBinding(SupportsShouldProcess)]
param()

# --------------------------------------------------------------------------------------------------
#region Functions
function Set-DwordRegistryValue {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [int]$Value
    )

    if (-not $PSCmdlet.ShouldProcess("$Path\$Name", "Set DWORD value $Value")) {
        return
    }

    try {
        if (-not (Test-Path $Path)) {
            New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Host "[ERROR] Failed to set registry value '$Path\$Name': $_" -ForegroundColor Red
        exit 1
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Channel Selection
if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Cyan
}

Write-Host "Select a Windows Insider Channel:" -ForegroundColor Cyan
Write-Host "1) Dev"
Write-Host "2) Beta"
Write-Host "3) Release Preview"
$Choice = Read-Host "Enter your choice (1-3)"

# BranchReadinessLevel values: 2 = Dev, 4 = Beta, 8 = Release Preview.
switch ($Choice) {
    "1" { $Channel = "Dev";            $BranchLevel = 2 }
    "2" { $Channel = "Beta";           $BranchLevel = 4 }
    "3" { $Channel = "ReleasePreview"; $BranchLevel = 8 }
    default {
        Write-Host "[ERROR] Invalid choice. Exiting script." -ForegroundColor Red
        exit 1
    }
}
Write-Host "[INFO] Applying configuration for the '$Channel' channel..." -ForegroundColor Cyan
#endregion

# --------------------------------------------------------------------------------------------------
#region Telemetry
# Value 3 = Optional diagnostic data; required for Insider builds.
# The policy key alone acts as a ceiling. The Settings app reflects the effective
# device setting from the CurrentVersion policy path, so write both locations.
$PolicyDataCollPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"
$RuntimeDataCollPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection"
Set-DwordRegistryValue -Path $PolicyDataCollPath -Name "AllowTelemetry" -Value 3
Set-DwordRegistryValue -Path $RuntimeDataCollPath -Name "AllowTelemetry" -Value 3
#endregion

# --------------------------------------------------------------------------------------------------
#region Windows Update / Preview Builds
$WuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
# Value 2 = enable preview builds. Value 1 would instead stop flighting once
# the next public release is available, which prevents automatic enrollment.
# The policy is called ManagePreviewBuilds, but WindowsUpdate.admx stores it under this value name.
Set-DwordRegistryValue -Path $WuPath -Name "ManagePreviewBuildsPolicyValue" -Value 2
Set-DwordRegistryValue -Path $WuPath -Name "BranchReadinessLevel" -Value $BranchLevel
Set-DwordRegistryValue -Path $WuPath -Name "DeferFeatureUpdates" -Value 1
Set-DwordRegistryValue -Path $WuPath -Name "DeferFeatureUpdatesPeriodInDays" -Value 0

# Surface the Insider option in Settings on builds that still check PreviewBuilds policy.
$PreviewBuildsPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PreviewBuilds"
Set-DwordRegistryValue -Path $PreviewBuildsPath -Name "AllowBuildPreview" -Value 1
#endregion

# --------------------------------------------------------------------------------------------------
#region Apply Changes
Write-Host "[INFO] Restarting Windows Update and telemetry services..." -ForegroundColor Cyan
try {
    Restart-Service -Name "wuauserv" -Force -ErrorAction Stop
}
catch {
    Write-Host "[WARNING] Failed to restart Windows Update. Restart the computer to apply the settings: $_" -ForegroundColor Yellow
}
# DiagTrack may be disabled on hardened systems.
Restart-Service -Name "DiagTrack" -Force -ErrorAction SilentlyContinue
if ($WhatIfPreference) {
    Write-Host "[INFO] Preview only: Windows Insider channel '$Channel' was not configured." -ForegroundColor Cyan
}
else {
    Write-Host "[SUCCESS] Configured Windows Insider channel '$Channel'." -ForegroundColor Green
}
#endregion
