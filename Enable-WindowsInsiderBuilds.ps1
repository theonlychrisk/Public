#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Enables Windows Insider builds and configures the desired Insider channel.

.DESCRIPTION
    Preview builds require optional diagnostic data, so the script also raises the diagnostic data
    level of the computer.

    Before the first change, the previous registry values are saved under
    HKLM:\SOFTWARE\Enable-WindowsInsiderBuilds. -Undo restores them. Values that were set by a
    version before v1.4 cannot be undone, and an installed preview build stays installed.

.PARAMETER Undo
    Restores the registry values from before the first run. Default: not set

.EXAMPLE
    .\Enable-WindowsInsiderBuilds.ps1 -WhatIf

    Shows which registry values would be set and which services would be restarted.

.EXAMPLE
    .\Enable-WindowsInsiderBuilds.ps1 -Undo

    Restores the previous registry values, including the diagnostic data level.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Reference:  https://learn.microsoft.com/windows-insider/business/manage-builds
    Changelog:  v1.0 - Initial version
                v1.1 - Exit code on invalid choice, output style aligned, Get-Help fixed, -WhatIf support
                v1.2 - Script stops if a registry value cannot be set, failed service restart reported
                v1.3 - Preview builds are enabled with the registry value that Windows reads
                v1.4 - Previous values are saved, -Undo added, diagnostic data level mentioned, Dev channel renamed
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Undo
)

# --------------------------------------------------------------------------------------------------
#region Functions
function Set-RegistryValue {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [object]$Value,

        [string]$Type = "DWord"
    )

    if (-not $PSCmdlet.ShouldProcess("$Path\$Name", "Set $Type value $Value")) {
        return
    }

    try {
        if (-not (Test-Path $Path)) {
            New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Host "[ERROR] Failed to set registry value '$Path\$Name': $_" -ForegroundColor Red
        exit 1
    }
}

function Remove-RegistryValue {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Get-RegistryState -Path $Path -Name $Name).Exists) {
        return
    }
    if (-not $PSCmdlet.ShouldProcess("$Path\$Name", "Remove value")) {
        return
    }

    try {
        Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop
    }
    catch {
        Write-Host "[ERROR] Failed to remove registry value '$Path\$Name': $_" -ForegroundColor Red
        exit 1
    }
}

function Get-RegistryState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $State = [PSCustomObject]@{
        Path   = $Path
        Name   = $Name
        Exists = $false
        Type   = $null
        Value  = $null
    }
    if (Test-Path $Path) {
        $Key = Get-Item -Path $Path -ErrorAction Stop
        if ($Key.GetValueNames() -contains $Name) {
            $State.Exists = $true
            $State.Type = $Key.GetValueKind($Name).ToString()
            $State.Value = $Key.GetValue($Name)
        }
    }
    return $State
}

function Restart-UpdateService {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    if (-not $PSCmdlet.ShouldProcess("wuauserv, DiagTrack", "Restart services")) {
        return
    }

    Write-Host "[INFO] Restarting Windows Update and telemetry services..." -ForegroundColor Cyan
    try {
        Restart-Service -Name "wuauserv" -Force -ErrorAction Stop
    }
    catch {
        Write-Host "[WARNING] Failed to restart Windows Update. Restart the computer to apply the settings: $_" -ForegroundColor Yellow
    }
    # DiagTrack may be disabled on hardened systems.
    Restart-Service -Name "DiagTrack" -Force -ErrorAction SilentlyContinue
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Read Saved Values
if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Cyan
}

# Only administrators can write to this key, so the saved values can be trusted by -Undo.
$BackupPath = "HKLM:\SOFTWARE\Enable-WindowsInsiderBuilds"
$BackupName = "PreviousValues"
try {
    $Backup = Get-RegistryState -Path $BackupPath -Name $BackupName
}
catch {
    Write-Host "[ERROR] Failed to read the saved registry values: $_" -ForegroundColor Red
    exit 1
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Undo
if ($Undo) {
    if (-not $Backup.Exists) {
        Write-Host "[ERROR] No saved registry values found. Nothing was changed." -ForegroundColor Red
        exit 1
    }

    Write-Host "[INFO] Restoring the previous registry values..." -ForegroundColor Cyan
    try {
        $PreviousValues = ConvertFrom-Json -InputObject $Backup.Value -ErrorAction Stop
    }
    catch {
        Write-Host "[ERROR] The saved registry values are damaged. Nothing was changed: $_" -ForegroundColor Red
        exit 1
    }
    foreach ($Previous in $PreviousValues) {
        if ($Previous.Exists) {
            Set-RegistryValue -Path $Previous.Path -Name $Previous.Name -Value $Previous.Value -Type $Previous.Type
        }
        else {
            Remove-RegistryValue -Path $Previous.Path -Name $Previous.Name
        }
    }
    Remove-RegistryValue -Path $BackupPath -Name $BackupName
    Restart-UpdateService

    if ($WhatIfPreference) {
        Write-Host "[INFO] Preview only: The previous registry values were not restored." -ForegroundColor Cyan
    }
    else {
        Write-Host "[SUCCESS] Restored the previous registry values." -ForegroundColor Green
        Write-Host "[INFO] An installed preview build stays installed." -ForegroundColor Cyan
    }
    exit 0
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Channel Selection
Write-Host "[WARNING] Preview builds require optional diagnostic data. The diagnostic data level of this computer will be raised." -ForegroundColor Yellow
Write-Host "Select a Windows Insider Channel:" -ForegroundColor Cyan
Write-Host "1) Experimental (formerly Dev)"
Write-Host "2) Beta"
Write-Host "3) Release Preview"
$Choice = Read-Host "Enter your choice (1-3)"

# BranchReadinessLevel values: 2 = Experimental (formerly Dev), 4 = Beta, 8 = Release Preview.
switch ($Choice) {
    "1" { $Channel = "Experimental";   $BranchLevel = 2 }
    "2" { $Channel = "Beta";           $BranchLevel = 4 }
    "3" { $Channel = "ReleasePreview"; $BranchLevel = 8 }
    default {
        Write-Host "[ERROR] Invalid choice. Exiting script." -ForegroundColor Red
        exit 1
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Define Registry Values
# The policy key alone acts as a ceiling. The Settings app reflects the effective
# device setting from the CurrentVersion policy path, so write both locations.
$PolicyDataCollPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"
$RuntimeDataCollPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection"
$WuPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
$PreviewBuildsPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PreviewBuilds"

$Settings = @(
    # Value 3 = Optional diagnostic data; required for Insider builds.
    @{ Path = $PolicyDataCollPath; Name = "AllowTelemetry"; Value = 3 }
    @{ Path = $RuntimeDataCollPath; Name = "AllowTelemetry"; Value = 3 }
    # Value 2 = enable preview builds. Value 1 would instead stop flighting once
    # the next public release is available, which prevents automatic enrollment.
    # The policy is called ManagePreviewBuilds, but WindowsUpdate.admx stores it under this value name.
    @{ Path = $WuPath; Name = "ManagePreviewBuildsPolicyValue"; Value = 2 }
    @{ Path = $WuPath; Name = "BranchReadinessLevel"; Value = $BranchLevel }
    @{ Path = $WuPath; Name = "DeferFeatureUpdates"; Value = 1 }
    @{ Path = $WuPath; Name = "DeferFeatureUpdatesPeriodInDays"; Value = 0 }
    # Surface the Insider option in Settings on builds that still check PreviewBuilds policy.
    @{ Path = $PreviewBuildsPath; Name = "AllowBuildPreview"; Value = 1 }
)
#endregion

# --------------------------------------------------------------------------------------------------
#region Save Previous Values
# A second run must not overwrite the original values with those set by this script.
if (-not $Backup.Exists -and -not $WhatIfPreference) {
    Write-Host "[INFO] Saving the previous registry values under '$BackupPath'..." -ForegroundColor Cyan
    try {
        $PreviousValues = @(foreach ($Setting in $Settings) {
            Get-RegistryState -Path $Setting.Path -Name $Setting.Name
        })
        $Json = ConvertTo-Json -InputObject $PreviousValues -Compress -ErrorAction Stop
    }
    catch {
        Write-Host "[ERROR] Failed to read the current registry values. Nothing was changed: $_" -ForegroundColor Red
        exit 1
    }
    Set-RegistryValue -Path $BackupPath -Name $BackupName -Value $Json -Type "String"
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Apply Changes
Write-Host "[INFO] Applying configuration for the '$Channel' channel..." -ForegroundColor Cyan
foreach ($Setting in $Settings) {
    Set-RegistryValue @Setting
}
Restart-UpdateService

if ($WhatIfPreference) {
    Write-Host "[INFO] Preview only: Windows Insider channel '$Channel' was not configured." -ForegroundColor Cyan
}
else {
    Write-Host "[SUCCESS] Configured Windows Insider channel '$Channel'. Run the script with -Undo to restore the previous values." -ForegroundColor Green
}
#endregion
