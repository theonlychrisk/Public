#Requires -Version 5.1
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Removes macOS Finder junk files (.DS_Store, ._*) recursively.

.DESCRIPTION
    Files starting with "._" are only removed if they have the AppleDouble header that macOS writes.
    Other files with such a name are kept.

.PARAMETER Path
    Root directory for the recursive search. Mandatory, no default value.

.EXAMPLE
    .\Remove-MacFinderJunk.ps1 -Path "D:\USB-Stick"

    Lists all .DS_Store and ._* files on the USB stick and removes them after confirmation.

.EXAMPLE
    .\Remove-MacFinderJunk.ps1 -Path "D:\USB-Stick" -WhatIf

    Shows which files would be removed.

.NOTES
    Author:     Christian Kumpfmueller, GPT-5.4, Claude Opus 5.5, Claude Opus 5.6
    Credits:    https://awesometoast.com/delete-all-instances-of-ds_store-in-windows/
    Date:       2026-12-22
    Changelog:  v1.0 - Initial version
                v1.1 - Aligned with AGENTS.md (help, naming, output colors, Y/N prompt), inaccessible folders reported
                v1.2 - -WhatIf support, remaining files are still removed if one fails
                v1.3 - Path is mandatory instead of C:\, ._* files without AppleDouble header are kept
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

# --------------------------------------------------------------------------------------------------
#region Functions
function Test-AppleDoubleFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )

    $Header = New-Object -TypeName "byte[]" -ArgumentList 4
    $Stream = [System.IO.File]::Open($FilePath, "Open", "Read", "ReadWrite")
    try {
        $BytesRead = $Stream.Read($Header, 0, 4)
    }
    finally {
        $Stream.Dispose()
    }
    # 0x00051607 is the magic number of the AppleDouble format.
    return ($BytesRead -eq 4) -and ([BitConverter]::ToString($Header) -eq "00-05-16-07")
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Validate Input Path
if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    Write-Host "[ERROR] The path '$Path' was not found or is not a directory." -ForegroundColor Red
    exit 1
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Find Matching Files
Write-Host "[INFO] Scanning '$Path' for macOS Finder junk files. This can take some time..." -ForegroundColor Cyan
# Inaccessible folders (e.g. System Volume Information) are collected instead of aborting the scan.
$Candidates = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue -ErrorVariable ScanErrors |
    Where-Object { $_.Name -eq ".DS_Store" -or $_.Name -like "._*" })

if ($ScanErrors.Count -gt 0) {
    Write-Host "[WARNING] $($ScanErrors.Count) folder(s) could not be accessed and were skipped." -ForegroundColor Yellow
}

$OtherCount = 0
$Files = @(foreach ($File in $Candidates) {
    if ($File.Name -eq ".DS_Store") {
        $File
        continue
    }
    try {
        if (Test-AppleDoubleFile -FilePath $File.FullName) {
            $File
        }
        else {
            $OtherCount++
        }
    }
    catch {
        Write-Host "[WARNING] Skipped '$($File.FullName)', the file could not be read: $_" -ForegroundColor Yellow
    }
})

if ($OtherCount -gt 0) {
    Write-Host "[INFO] Kept $OtherCount file(s) starting with '._' that were not created by macOS." -ForegroundColor Cyan
}

if ($Files.Count -eq 0) {
    Write-Host "[INFO] No matching files found." -ForegroundColor Cyan
    exit 0
}

Write-Host "[INFO] Found $($Files.Count) matching file(s):" -ForegroundColor Cyan
$Files | ForEach-Object { Write-Host "  $($_.FullName)" }
#endregion

# --------------------------------------------------------------------------------------------------
#region Confirm and Remove
if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No files will actually be removed." -ForegroundColor Cyan
}
else {
    $Answer = Read-Host "`nRemove these files permanently? (Y/N)"
    if ($Answer -ne "Y") {
        Write-Host "[INFO] Operation canceled. No files were removed." -ForegroundColor Cyan
        exit 0
    }
    Write-Host "[INFO] Removing matching files..." -ForegroundColor Cyan
}

$FailedCount = 0
foreach ($File in $Files) {
    try {
        Remove-Item -LiteralPath $File.FullName -Force -ErrorAction Stop -WhatIf:$WhatIfPreference
    }
    catch {
        Write-Host "[ERROR] Failed to remove '$($File.FullName)': $_" -ForegroundColor Red
        $FailedCount++
    }
}

if ($FailedCount -gt 0) {
    Write-Host "[ERROR] $FailedCount of $($Files.Count) file(s) could not be removed." -ForegroundColor Red
    exit 1
}
if (-not $WhatIfPreference) {
    Write-Host "[SUCCESS] Removed $($Files.Count) file(s)." -ForegroundColor Green
}
#endregion
