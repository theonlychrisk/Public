#Requires -Version 5.1

<#
.SYNOPSIS
    Updates installed PowerShell modules and optionally removes older duplicate versions.

.DESCRIPTION
    This script:
    - shows currently loaded Azure/Graph-related modules
    - unloads AzureAD/AzureADPreview to avoid conflicts with Az/Graph cmdlets
    - optionally updates all installed modules via PowerShellGet
    - optionally removes older duplicate module versions

    Note: To uninstall modules installed in the AllUsers scope, run PowerShell as Administrator.

.EXAMPLE
    .\Update-ModulesAndCleanup.ps1 -WhatIf

    Runs the script in preview mode. Update-Module and Uninstall-Module actions are simulated,
    while interactive prompts (Read-Host) still appear.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Changelog:  v1.1 - Aligned comments and output style with Public scripts
                v1.2 - Aligned with AGENTS.md (naming, output colors), Get-Help fixed
                v1.3 - Failed updates and uninstalls are counted and no longer reported as success
                v1.4 - Modules that were already current are no longer reported as updated
#>

[CmdletBinding(SupportsShouldProcess)]
param()

# --------------------------------------------------------------------------------------------------
#region Preparation
if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Cyan
}

Write-Host "[INFO] Loaded Azure/Graph modules:" -ForegroundColor Cyan
Get-Module | Where-Object { $_.Name -like "*Azure*" -or $_.Name -like "*Graph*" } | Out-Host

# AzureAD/AzureADPreview can shadow cmdlets from Az/Graph in the same session.
Remove-Module -Name AzureAD -ErrorAction SilentlyContinue
Remove-Module -Name AzureADPreview -ErrorAction SilentlyContinue

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Host "[WARNING] Not running as Administrator. Updating/uninstalling modules installed in the 'AllUsers' scope may fail." -ForegroundColor Yellow
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Read Installed Modules (Latest Version Only)
# Get-InstalledModule -AllVersions requires -Name, so older versions are queried per module below.
Write-Host "[INFO] Checking installed modules..." -ForegroundColor Cyan
$AllModules = Get-InstalledModule

$UpdateChoice = Read-Host "Do you want to update all modules to their latest versions? (Y/N)"

if ($UpdateChoice -eq "Y") {
    Write-Host "[INFO] Updating modules..." -ForegroundColor Cyan
    $FailedUpdates = 0
    foreach ($Module in $AllModules) {
        Write-Host "[INFO] Checking for updates: $($Module.Name)" -ForegroundColor Cyan
        try {
            Update-Module -Name $Module.Name -ErrorAction Stop -WhatIf:$WhatIfPreference
            if ($WhatIfPreference) {
                Write-Host "[INFO] Preview only: $($Module.Name) was not actually updated." -ForegroundColor Cyan
            }
            else {
                Write-Host "[SUCCESS] $($Module.Name) is up to date." -ForegroundColor Green
            }
        }
        catch {
            Write-Host "[ERROR] Failed to update $($Module.Name): $_" -ForegroundColor Red
            $FailedUpdates++
        }
    }
    if ($FailedUpdates -gt 0) {
        Write-Host "[WARNING] Update process finished, but $FailedUpdates module(s) could not be updated." -ForegroundColor Yellow
    }
    else {
        Write-Host "[SUCCESS] Update process complete." -ForegroundColor Green
    }

    # Update-Module installs side-by-side; refreshing ensures duplicate detection uses current state.
    Write-Host "[INFO] Refreshing module list after update..." -ForegroundColor Cyan
    $AllModules = Get-InstalledModule
}
else {
    Write-Host "[INFO] Update skipped by user." -ForegroundColor Cyan
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Detect Duplicate (Older) Module Versions
Write-Host "[INFO] Checking for duplicate modules..." -ForegroundColor Cyan
$DuplicateModules = @{}
$LatestVersions   = @{}

foreach ($Module in $AllModules) {
    $ModuleName    = $Module.Name
    $LatestVersion = $Module.Version
    $LatestVersions[$ModuleName] = $LatestVersion
    Write-Host "$ModuleName - $LatestVersion"

    $OlderVersions = @(Get-InstalledModule -Name $ModuleName -AllVersions |
                        Where-Object Version -NE $LatestVersion)

    if ($OlderVersions.Count -gt 0) {
        $DuplicateModules[$ModuleName] = $OlderVersions
        foreach ($OldVersion in $OlderVersions) {
            Write-Host "  Older version found: $($OldVersion.Version)" -ForegroundColor DarkGray
        }
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Optional Duplicate Uninstall
if ($DuplicateModules.Count -gt 0) {
    $UninstallChoice = Read-Host "Duplicate modules found. Do you want to uninstall them? (Y/N)"

    if ($UninstallChoice -eq "Y") {
        $FailedUninstalls = 0
        foreach ($ModuleName in $DuplicateModules.Keys) {
            Write-Host "$ModuleName - $($LatestVersions[$ModuleName])"

            # Unload the module to avoid "module is in use" errors.
            Remove-Module -Name $ModuleName -ErrorAction SilentlyContinue

            foreach ($OldModule in $DuplicateModules[$ModuleName]) {
                Write-Host "[INFO] Uninstalling version $($OldModule.Version)..." -ForegroundColor Cyan -NoNewline
                try {
                    $OldModule | Uninstall-Module -Force -ErrorAction Stop -WhatIf:$WhatIfPreference
                    if ($WhatIfPreference) {
                        Write-Host " Preview only, nothing removed." -ForegroundColor Cyan
                    }
                    else {
                        Write-Host " Done." -ForegroundColor Green
                    }
                }
                catch {
                    Write-Host " [ERROR] Failed: $_" -ForegroundColor Red
                    $FailedUninstalls++
                }
            }
        }
        if ($FailedUninstalls -gt 0) {
            Write-Host "[WARNING] Uninstallation process finished, but $FailedUninstalls version(s) could not be removed." -ForegroundColor Yellow
        }
        else {
            Write-Host "[SUCCESS] Uninstallation process complete." -ForegroundColor Green
        }
    }
    else {
        Write-Host "[INFO] Uninstallation skipped by user." -ForegroundColor Cyan
    }
}
else {
    Write-Host "[INFO] No duplicate modules found." -ForegroundColor Cyan
}
#endregion