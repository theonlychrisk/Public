#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Enables Windows Insider builds and configures the desired Insider channel.

.NOTES
    Author:     Christian Kumpfmueller, Claude Sonnet 4.6 High
    Date:       2026-06-18
    Changelog:  v1.0 - Initial version
#>

# Prompt the user to select an Insider channel
Write-Host "Select a Windows Insider Channel:" -ForegroundColor Cyan
Write-Host "1) Dev"
Write-Host "2) Beta"
Write-Host "3) Release Preview"
$Choice = Read-Host "Enter your choice (1-3)"

function Set-DwordRegistryValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [int]$Value
    )

    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }

    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

# Map the choice to the correct registry value
switch ($Choice) {
    "1" { $Channel = "Dev";            $BranchLevel = 2 }
    "2" { $Channel = "Beta";           $BranchLevel = 4 }
    "3" { $Channel = "ReleasePreview"; $BranchLevel = 8 }
    Default {
        Write-Host "[ERROR] Invalid choice. Exiting script." -ForegroundColor Red
        exit
    }
}
Write-Host "[INFO] Applying configurations for the '$Channel' channel..." -ForegroundColor Yellow

# --- Telemetry ---
# Value 3 = Optional diagnostic data; required for Insider builds.
# The policy key alone acts as a ceiling. The Settings app reflects the effective
# device setting from the CurrentVersion policy path, so write both locations.
$PolicyDataCollPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"
$RuntimeDataCollPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection"
Set-DwordRegistryValue -Path $PolicyDataCollPath -Name "AllowTelemetry" -Value 3
Set-DwordRegistryValue -Path $RuntimeDataCollPath -Name "AllowTelemetry" -Value 3

# --- Windows Update / Preview Builds ---
$WuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
# Value 2 = enable preview builds. Value 1 would instead stop flighting once
# the next public release is available, which prevents automatic enrollment.
Set-DwordRegistryValue -Path $WuPath -Name "ManagePreviewBuilds" -Value 2
Set-DwordRegistryValue -Path $WuPath -Name "BranchReadinessLevel" -Value $BranchLevel
Set-DwordRegistryValue -Path $WuPath -Name "DeferFeatureUpdates" -Value 1
Set-DwordRegistryValue -Path $WuPath -Name "DeferFeatureUpdatesPeriodInDays" -Value 0

# Surface the Insider option in Settings on builds that still check PreviewBuilds policy.
$PreviewBuildsPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PreviewBuilds"
Set-DwordRegistryValue -Path $PreviewBuildsPath -Name "AllowBuildPreview" -Value 1

# Restart Windows Update service to apply changes
Write-Host "[INFO] Restarting Windows Update service..." -ForegroundColor Yellow
Restart-Service -Name "wuauserv" -Force
Restart-Service -Name "DiagTrack" -Force -ErrorAction SilentlyContinue
Write-Host "[INFO] Successfully configured for '$Channel'." -ForegroundColor Green
