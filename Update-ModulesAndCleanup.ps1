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
    Date:       2026-07-15
    Changelog:  v1.1 - Aligned comments and output style with Public scripts
#>

[CmdletBinding(SupportsShouldProcess)]
param()

if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Yellow
}

Get-Module | Where-Object { $_.Name -like "*Azure*" -or $_.Name -like "*Graph*" }

# AzureAD/AzureADPreview can shadow cmdlets from Az/Graph in the same session.
Remove-Module AzureAD -ErrorAction SilentlyContinue
Remove-Module AzureADPreview -ErrorAction SilentlyContinue

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "[WARNING] Not running as Administrator. Updating/uninstalling modules installed in the 'AllUsers' scope may fail." -ForegroundColor Yellow
}

# --- Read installed modules (latest version only) ---
# Note: Get-InstalledModule -AllVersions requires -Name for a single module.
# Therefore, fetch latest versions first and query older versions per module below.
Write-Host "[INFO] Checking installed modules..." -ForegroundColor Cyan
$allModules = Get-InstalledModule

$updateChoice = Read-Host "Do you want to update all modules to their latest versions? (Y/N)"

if ($updateChoice -eq "Y") {
    Write-Host "[INFO] Updating modules..." -ForegroundColor Yellow
    foreach ($module in $allModules) {
        Write-Host "[INFO] Checking for updates: $($module.Name)" -ForegroundColor Yellow
        try {
            Update-Module -Name $module.Name -ErrorAction Stop -WhatIf:$WhatIfPreference
            if ($WhatIfPreference) {
                Write-Host "[INFO] Preview only: $($module.Name) was not actually updated." -ForegroundColor Yellow
            }
            else {
                Write-Host "[SUCCESS] Updated $($module.Name)." -ForegroundColor Green
            }
        }
        catch {
            Write-Host "[ERROR] Failed to update $($module.Name): $($_.Exception.Message)" -ForegroundColor Red
        }
    }
    Write-Host "[SUCCESS] Update process complete." -ForegroundColor Green

    # Update-Module installs side-by-side; refreshing ensures duplicate detection uses current state.
    Write-Host "[INFO] Refreshing module list after update..." -ForegroundColor Cyan
    $allModules = Get-InstalledModule
}
else {
    Write-Host "[INFO] Update skipped by user." -ForegroundColor Yellow
}

# --- Detect duplicate (older) module versions ---
Write-Host "[INFO] Checking for duplicate modules..." -ForegroundColor Cyan
$duplicateModules = @{}
$latestVersions   = @{}

foreach ($module in $allModules) {
    $moduleName    = $module.Name
    $latestVersion = $module.Version
    $latestVersions[$moduleName] = $latestVersion
    Write-Host "$moduleName - $latestVersion" -ForegroundColor Green

    $olderVersions = @(Get-InstalledModule -Name $moduleName -AllVersions |
                        Where-Object Version -NE $latestVersion)

    if ($olderVersions.Count -gt 0) {
        $duplicateModules[$moduleName] = $olderVersions
        foreach ($oldVersion in $olderVersions) {
            Write-Host "  [INFO] Older version found: $moduleName - $($oldVersion.Version)" -ForegroundColor Magenta
        }
    }
}

# --- Optional duplicate uninstall ---
if ($duplicateModules.Count -gt 0) {
    $uninstallChoice = Read-Host "Duplicate modules found. Do you want to uninstall them? (Y/N)"

    if ($uninstallChoice -eq "Y") {
        foreach ($moduleName in $duplicateModules.Keys) {
            Write-Host "$moduleName - $($latestVersions[$moduleName])" -ForegroundColor Green

            # Unload module from current session to avoid "module is in use" errors.
            Remove-Module -Name $moduleName -ErrorAction SilentlyContinue

            foreach ($oldModule in $duplicateModules[$moduleName]) {
                Write-Host "[INFO] Uninstalling version $($oldModule.Version)..." -ForegroundColor Yellow -NoNewline
                try {
                    $oldModule | Uninstall-Module -Force -ErrorAction Stop -WhatIf:$WhatIfPreference
                    if ($WhatIfPreference) {
                        Write-Host " [INFO] Preview only, nothing removed." -ForegroundColor Yellow
                    }
                    else {
                        Write-Host " [SUCCESS] Done." -ForegroundColor Green
                    }
                }
                catch {
                    Write-Host " [ERROR] Failed: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }
        Write-Host "[SUCCESS] Uninstallation process complete." -ForegroundColor Green
    }
    else {
        Write-Host "[INFO] Uninstallation skipped by user." -ForegroundColor Yellow
    }
}
else {
    Write-Host "[INFO] No duplicate modules found." -ForegroundColor Green
}