#Requires -Version 5.1

<#
.SYNOPSIS
    Gets the original Windows installation date using multiple methods.

.DESCRIPTION
    Feature updates reset the install date of the running OS. Windows keeps the data of
    previous installations under HKLM:\SYSTEM\Setup\Source OS*, so the oldest entry there
    is the original installation date.

    Methods are tried in sequence until one succeeds:
    1. Registry (oldest "Source OS" entry)
    2. CIM/WMI (install date of the running OS)
    3. systeminfo (English Windows with M/d/yyyy date format only)

    The output shows which method was used. Methods 2 and 3 return the date of the last feature
    update if the data of previous installations is missing.

.EXAMPLE
    .\Get-WindowsInstallDate.ps1
    Displays the Windows installation date in yyyy-MM-dd format.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Changelog:  v1.0 - Initial version
                v1.1 - Oldest registry entry used, UTC conversion fixed, admin rights no longer required, Get-Help fixed
                v1.2 - Method shown, warning if the date may be that of a feature update
#>

[CmdletBinding()]
param()

# --------------------------------------------------------------------------------------------------
#region Functions
function Get-WindowsInstallDate {
    # Method 1: Registry.
    try {
        $RegPath = "HKLM:\SYSTEM\Setup\Source*"
        if (Test-Path $RegPath) {
            $RegDate = (Get-ItemProperty -Path $RegPath -ErrorAction Stop).InstallDate |
                Sort-Object |
                Select-Object -First 1

            if ($RegDate) {
                # InstallDate is stored as Unix time in UTC.
                return [PSCustomObject]@{
                    Date       = [DateTimeOffset]::FromUnixTimeSeconds($RegDate).LocalDateTime
                    Method     = "registry, oldest previous installation"
                    IsOriginal = $true
                }
            }
        }
    }
    catch {
        Write-Debug "Registry method failed: $_"
    }

    # Method 2: CIM/WMI.
    try {
        $CimDate = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).InstallDate
        if ($CimDate) {
            return [PSCustomObject]@{
                Date       = $CimDate
                Method     = "CIM, running Windows"
                IsOriginal = $false
            }
        }
    }
    catch {
        Write-Debug "CIM method failed: $_"
    }

    # Method 3: systeminfo.
    try {
        $SysInfo = systeminfo | Select-String "Original Install Date"
        if ($SysInfo -match "\d{1,2}/\d{1,2}/\d{4}") {
            return [PSCustomObject]@{
                Date       = [datetime]::ParseExact($Matches[0], "M/d/yyyy", [cultureinfo]::InvariantCulture)
                Method     = "systeminfo, running Windows"
                IsOriginal = $false
            }
        }
    }
    catch {
        Write-Debug "systeminfo method failed: $_"
    }

    throw "Failed to retrieve Windows install date using all available methods."
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Main
try {
    $Result = Get-WindowsInstallDate
    Write-Host "[SUCCESS] Windows installation date: $($Result.Date.ToString("yyyy-MM-dd")) ($($Result.Method))" -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] $_" -ForegroundColor Red
    exit 1
}
if (-not $Result.IsOriginal) {
    Write-Host "[WARNING] No previous installation found. If a feature update was installed, this may be its date instead." -ForegroundColor Yellow
}
#endregion
