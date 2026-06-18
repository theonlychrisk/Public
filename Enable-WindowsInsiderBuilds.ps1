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
# Value 3 = Full/Diagnostic data; required for Insider builds
$DataCollPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"
if (-not (Test-Path $DataCollPath)) { New-Item -Path $DataCollPath -Force | Out-Null }
Set-ItemProperty -Path $DataCollPath -Name "AllowTelemetry" -Value 3 -Type DWord

# --- Windows Update / Preview Builds ---
$WuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
if (-not (Test-Path $WuPath)) { New-Item -Path $WuPath -Force | Out-Null }
Set-ItemProperty -Path $WuPath -Name "ManagePreviewBuilds" -Value 1 -Type DWord
Set-ItemProperty -Path $WuPath -Name "BranchReadinessLevel" -Value $BranchLevel -Type DWord

# Restart Windows Update service to apply changes
Write-Host "[INFO] Restarting Windows Update service..." -ForegroundColor Yellow
Restart-Service -Name "wuauserv" -Force
Write-Host "[INFO] Successfully configured for '$Channel'." -ForegroundColor Green
