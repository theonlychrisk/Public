#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Gets Windows installation date using multiple methods.

.DESCRIPTION
    This script attempts to retrieve the Windows installation date using three different methods:
    1. Registry query
    2. CIM/WMI query
    3. Systeminfo command
    Methods are tried in sequence until one succeeds.

.EXAMPLE
    .\Get-WindowsInstallDate.ps1
    Returns Windows installation date in YYYY-MM-DD format.

.OUTPUTS
    System.DateTime

.NOTES
    Author:     Christian Kumpfmueller, Claude Sonnet 4.6 High
    Date:       2025-12-05
    Changelog:  v1.0 - Initial version
#>

function Get-WindowsInstallDate {
    # Method 1: Try to get date from registry
    try {
        $RegPath = "HKLM:\System\Setup\Source*"
        if (Test-Path $RegPath) {
            $RegDate = Get-ItemProperty -Path Registry::HKEY_LOCAL_MACHINE\SYSTEM\Setup\Source* |
                Select-Object -ExpandProperty InstallDate |
                Sort-Object -Descending |
                Select-Object -First 1

            return ([datetime]"1970-01-01").AddSeconds($RegDate)  # Convert from Unix timestamp
        }
    }
    catch {
        Write-Debug "Registry method failed: $_"
    }

    # Method 2: Use CIM/WMI query
    try {
        $CimDate = (Get-CimInstance Win32_OperatingSystem).InstallDate
        if ($CimDate) { return $CimDate }
    }
    catch {
        Write-Debug "CIM method failed: $_"
    }

    # Method 3: Parse systeminfo command output
    try {
        $SysInfo = systeminfo | Select-String "Original Install Date"
        if ($SysInfo -match "\d{1,2}/\d{1,2}/\d{4}") {
            return [datetime]$matches[0]
        }
    }
    catch {
        Write-Debug "Systeminfo method failed: $_"
    }

    throw "Failed to retrieve Windows install date using all available methods"
}

# Execution Example
try {
    $InstallDate = Get-WindowsInstallDate
    Write-Host "[INFO] Windows Installation Date: $($InstallDate.ToString("yyyy-MM-dd"))" -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] $_" -ForegroundColor Red
}
