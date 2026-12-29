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

    Older versions are kept if the update of the module failed or if another installed module
    requires them. Only modules installed via PowerShellGet are checked, not your own scripts.

    The script stops without uninstalling anything if the installed modules cannot be read. The exit
    code is 1 in this case, or if an update or uninstallation failed.

    Note: To uninstall modules installed in the AllUsers scope, run PowerShell as Administrator.

.EXAMPLE
    .\Update-ModulesAndCleanup.ps1 -WhatIf

    Runs the script in preview mode. Update-Module and Uninstall-Module actions are simulated,
    while interactive prompts (Read-Host) still appear.

.NOTES
    Author:     ChrisK, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-28
    Changelog:  v1.1 - Aligned comments and output style with Public scripts
                v1.2 - Aligned with AGENTS.md (naming, output colors), Get-Help fixed
                v1.3 - Failed updates and uninstalls are counted and no longer reported as success
                v1.4 - Modules that were already current are no longer reported as updated
                v1.5 - Older versions kept if the update failed or another module requires them, exit code 1 on failures
                v1.6 - Script stops if the installed modules cannot be read
#>

[CmdletBinding(SupportsShouldProcess)]
param()

# --------------------------------------------------------------------------------------------------
#region Functions
function ConvertTo-FullVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Version
    )

    # [version] treats "3.0" and "3.0.0" as different and does not accept prerelease labels.
    $Parsed = [version]($Version -split "-")[0]
    return New-Object -TypeName System.Version -ArgumentList @(
        $Parsed.Major,
        $Parsed.Minor,
        [Math]::Max($Parsed.Build, 0),
        [Math]::Max($Parsed.Revision, 0)
    )
}

function Test-DependencyVersion {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Dependency,

        [Parameter(Mandatory = $true)]
        [string]$Version
    )

    $FullVersion = ConvertTo-FullVersion -Version $Version
    if ($Dependency.RequiredVersion -and $FullVersion -ne (ConvertTo-FullVersion -Version $Dependency.RequiredVersion)) {
        return $false
    }
    if ($Dependency.MinimumVersion -and $FullVersion -lt (ConvertTo-FullVersion -Version $Dependency.MinimumVersion)) {
        return $false
    }
    if ($Dependency.MaximumVersion -and $FullVersion -gt (ConvertTo-FullVersion -Version $Dependency.MaximumVersion)) {
        return $false
    }
    return $true
}

function Get-DependentModule {
    # Returns the first kept module that works with the older version, but not with the latest one.
    param(
        [Parameter(Mandatory = $true)]
        [object]$OldModule,

        [Parameter(Mandatory = $true)]
        [string]$LatestVersion,

        [Parameter(Mandatory = $true)]
        [object[]]$KeptModules
    )

    foreach ($Module in $KeptModules) {
        foreach ($Dependency in $Module.Dependencies) {
            if ($Dependency.Name -ne $OldModule.Name) {
                continue
            }
            $AcceptsOld = Test-DependencyVersion -Dependency $Dependency -Version $OldModule.Version
            $AcceptsLatest = Test-DependencyVersion -Dependency $Dependency -Version $LatestVersion
            if ($AcceptsOld -and -not $AcceptsLatest) {
                return $Module
            }
        }
    }
}
#endregion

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
#region Update Modules
# Get-InstalledModule -AllVersions requires -Name, so older versions are queried per module below.
Write-Host "[INFO] Checking installed modules..." -ForegroundColor Cyan
try {
    $AllModules = @(Get-InstalledModule -ErrorAction Stop)
}
catch {
    Write-Host "[ERROR] Failed to read the installed modules. Nothing was changed: $_" -ForegroundColor Red
    exit 1
}
$FailedUpdates = @()

$UpdateChoice = Read-Host "Do you want to update all modules to their latest versions? (Y/N)"

if ($UpdateChoice -eq "Y") {
    Write-Host "[INFO] Updating modules..." -ForegroundColor Cyan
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
            $FailedUpdates += $Module.Name
        }
    }
    if ($FailedUpdates.Count -gt 0) {
        Write-Host "[WARNING] Update process finished, but $($FailedUpdates.Count) module(s) could not be updated." -ForegroundColor Yellow
    }
    else {
        Write-Host "[SUCCESS] Update process complete." -ForegroundColor Green
    }

    # Update-Module installs side-by-side; refreshing ensures duplicate detection uses current state.
    Write-Host "[INFO] Refreshing module list after update..." -ForegroundColor Cyan
    try {
        $AllModules = @(Get-InstalledModule -ErrorAction Stop)
    }
    catch {
        Write-Host "[ERROR] Failed to read the installed modules. Nothing was uninstalled: $_" -ForegroundColor Red
        exit 1
    }
}
else {
    Write-Host "[INFO] Update skipped by user." -ForegroundColor Cyan
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Detect Duplicate (Older) Module Versions
Write-Host "[INFO] Checking for duplicate modules..." -ForegroundColor Cyan
$LatestVersions = @{}
$KeptModules = @($AllModules)
$Candidates = @()

foreach ($Module in $AllModules) {
    $LatestVersions[$Module.Name] = $Module.Version
    Write-Host "$($Module.Name) - $($Module.Version)"

    try {
        $OlderVersions = @(Get-InstalledModule -Name $Module.Name -AllVersions -ErrorAction Stop |
            Where-Object { $_.Version -ne $Module.Version })
    }
    catch {
        # An unknown older version could require a version that would be removed below.
        Write-Host "[ERROR] Failed to read the versions of $($Module.Name). Nothing was uninstalled: $_" -ForegroundColor Red
        exit 1
    }
    foreach ($OldModule in $OlderVersions) {
        Write-Host "  Older version found: $($OldModule.Version)" -ForegroundColor DarkGray
    }

    if ($OlderVersions.Count -gt 0 -and $FailedUpdates -contains $Module.Name) {
        Write-Host "[WARNING] Keeping all versions of $($Module.Name) because its update failed." -ForegroundColor Yellow
        $KeptModules += $OlderVersions
    }
    else {
        $Candidates += $OlderVersions
    }
}

# A kept version can itself require another older version, so repeat until nothing changes.
do {
    $KeptCount = $KeptModules.Count
    $Remaining = @()
    foreach ($OldModule in $Candidates) {
        try {
            $DependentModule = Get-DependentModule -OldModule $OldModule -LatestVersion $LatestVersions[$OldModule.Name] -KeptModules $KeptModules
        }
        catch {
            Write-Host "[WARNING] Keeping $($OldModule.Name) $($OldModule.Version), its dependencies could not be checked: $_" -ForegroundColor Yellow
            $KeptModules += $OldModule
            continue
        }
        if ($DependentModule) {
            Write-Host "[INFO] Keeping $($OldModule.Name) $($OldModule.Version), required by $($DependentModule.Name) $($DependentModule.Version)." -ForegroundColor Cyan
            $KeptModules += $OldModule
        }
        else {
            $Remaining += $OldModule
        }
    }
    $Candidates = $Remaining
} while ($KeptModules.Count -gt $KeptCount)
#endregion

# --------------------------------------------------------------------------------------------------
#region Optional Duplicate Uninstall
$FailedUninstalls = 0
if ($Candidates.Count -gt 0) {
    $UninstallChoice = Read-Host "Found $($Candidates.Count) older version(s) that can be removed. Do you want to uninstall them? (Y/N)"

    if ($UninstallChoice -eq "Y") {
        foreach ($OldModule in $Candidates) {
            # Unload the module to avoid "module is in use" errors.
            Remove-Module -Name $OldModule.Name -ErrorAction SilentlyContinue

            Write-Host "[INFO] Uninstalling $($OldModule.Name) $($OldModule.Version)..." -ForegroundColor Cyan -NoNewline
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
    Write-Host "[INFO] No older versions to remove." -ForegroundColor Cyan
}

if ($FailedUpdates.Count -gt 0 -or $FailedUninstalls -gt 0) {
    Write-Host "[ERROR] $($FailedUpdates.Count) update(s) and $FailedUninstalls uninstallation(s) failed." -ForegroundColor Red
    exit 1
}
#endregion
