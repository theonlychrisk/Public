#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Removes macOS Finder junk files (.DS_Store, ._*) recursively.

.PARAMETER Path
    Root directory for the recursive search. Default: C:\

.EXAMPLE
    .\Remove-MacFinderJunk.ps1 -Path "D:\USB-Stick"

    Lists all .DS_Store and ._* files on the USB stick and removes them after confirmation.

.NOTES
    Author:     Christian Kumpfmueller, GPT-5.4, Claude Opus 5.5
    Credits:    https://awesometoast.com/delete-all-instances-of-ds_store-in-windows/
    Date:       2026-11-18
    Changelog:  v1.0 - Initial version
                v1.1 - Aligned with AGENTS.md (help, naming, output colors, Y/N prompt), inaccessible folders reported
#>

[CmdletBinding()]
param(
    [string]$Path = "C:\"
)

#region ==== Validate Input Path ===================================================================
if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    Write-Host "[ERROR] The path '$Path' was not found or is not a directory." -ForegroundColor Red
    exit 1
}
#endregion =========================================================================================

#region ==== Find Matching Files ===================================================================
Write-Host "[INFO] Scanning '$Path' for macOS Finder junk files. This can take some time..." -ForegroundColor Cyan
# Inaccessible folders (e.g. System Volume Information) are collected instead of aborting the scan.
$Files = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue -ErrorVariable ScanErrors |
    Where-Object { $_.Name -eq ".DS_Store" -or $_.Name -like "._*" })

if ($ScanErrors.Count -gt 0) {
    Write-Host "[WARNING] $($ScanErrors.Count) folder(s) could not be accessed and were skipped." -ForegroundColor Yellow
}

if ($Files.Count -eq 0) {
    Write-Host "[INFO] No matching files found." -ForegroundColor Cyan
    exit 0
}

Write-Host "[INFO] Found $($Files.Count) matching file(s):" -ForegroundColor Cyan
$Files | ForEach-Object { Write-Host "  $($_.FullName)" }
#endregion =========================================================================================

#region ==== Confirm and Remove ====================================================================
$Answer = Read-Host "`nRemove these files permanently? (Y/N)"

if ($Answer -eq "Y") {
    try {
        Write-Host "[INFO] Removing matching files..." -ForegroundColor Cyan
        $Files | Remove-Item -Force -ErrorAction Stop
        Write-Host "[SUCCESS] Removed $($Files.Count) file(s)." -ForegroundColor Green
    }
    catch {
        Write-Host "[ERROR] Failed to remove files: $_" -ForegroundColor Red
        exit 1
    }
}
else {
    Write-Host "[INFO] Operation canceled. No files were removed." -ForegroundColor Cyan
}
#endregion =========================================================================================
