#Requires -Version 5.1

<#
.SYNOPSIS
    Disables Self-Service Purchase for all products and offer types in a Microsoft 365 tenant.

.DESCRIPTION
    Covers Microsoft products and third-party offer types (e.g. SaaS apps and Power BI visuals).
    Microsoft allows Self-Service Purchase for new products by default, so run the script regularly.

    Before the first change, the current values are exported to a CSV file. To restore a value, pass
    the Id and PolicyValue of a row to Update-MSCommerceProductPolicy, see the last example.

.PARAMETER BackupFolder
    Existing folder for the CSV export of the current values. Default: Documents folder of the user

.EXAMPLE
    .\Disable-M365SelfService.ps1

    Lists all products and offer types and disables Self-Service Purchase after confirmation.

.EXAMPLE
    .\Disable-M365SelfService.ps1 -WhatIf

    Shows for which products and offer types Self-Service Purchase would be disabled. The sign-in is
    still required, and a missing module is still installed.

.EXAMPLE
    Update-MSCommerceProductPolicy -PolicyId AllowSelfServicePurchase -ProductId "<Id>" -Value "<PolicyValue>"

    Restores the value of one product from the CSV file. For rows with the scope OfferType, use
    -OfferType instead of -ProductId.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Reference:  MC676124 - https://learn.microsoft.com/en-us/microsoft-365/admin/admin-overview/disable-self-service-purchase?view=o365-worldwide
                https://learn.microsoft.com/microsoft-365/commerce/allowselfservicepurchase-powershell
    Changelog:  v1.0 - Initial version
                v1.1 - Error handling fixed, policies queried only once, module handling aligned, Get-Help fixed
                v1.2 - Script stops if the module cannot be loaded or the policies cannot be read
                v1.3 - Confirmation prompt, -WhatIf support, exit code 1 if a product fails
                v1.4 - Products that still allow trials without payment method are disabled as well
                v1.5 - Third-party offer types included, current values exported before the first change
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$BackupFolder = [Environment]::GetFolderPath("MyDocuments")
)

# --------------------------------------------------------------------------------------------------
#region Module Installation
$ModuleName = "MSCommerce"
try {
    if (-not (Get-Module -ListAvailable -Name $ModuleName)) {
        Write-Host "[INFO] Installing module: $ModuleName" -ForegroundColor Cyan
        # The module is needed to read the policies, also in -WhatIf mode.
        Install-Module -Name $ModuleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop -WhatIf:$false
    }
    Import-Module -Name $ModuleName -Force -ErrorAction Stop
}
catch {
    Write-Host "[ERROR] Failed to install or import module '$ModuleName': $_" -ForegroundColor Red
    exit 1
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Connect to MSCommerce
try {
    Connect-MSCommerce -ErrorAction Stop
}
catch {
    Write-Host "[ERROR] Failed to connect to MSCommerce: $_" -ForegroundColor Red
    exit 1
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Query All Products and Offer Types
try {
    # Without -Scope, only Microsoft products are returned.
    $Products = @(Get-MSCommerceProductPolicies -PolicyId AllowSelfServicePurchase -ErrorAction Stop)
    $OfferTypes = @(Get-MSCommerceProductPolicies -PolicyId AllowSelfServicePurchase -Scope OfferType -ErrorAction Stop)
}
catch {
    Write-Host "[ERROR] Failed to query the policies: $_" -ForegroundColor Red
    exit 1
}
# An empty or $null result must not be reported as "already disabled" below.
if (-not $Products) {
    Write-Host "[ERROR] No product policies were returned. The Self-Service Purchase status is unknown." -ForegroundColor Red
    exit 1
}
$OfferTypesUnknown = -not $OfferTypes
if ($OfferTypesUnknown) {
    Write-Host "[WARNING] No third-party offer types were returned. Their Self-Service Purchase status is unknown." -ForegroundColor Yellow
}

# Microsoft documents these IDs, but not whether ScopeId or ScopeValue contains them.
$KnownOfferTypes = @("SaaS", "POWERBIVISUALS", "DYNAMICSCE", "DYNAMICSBC")
$Policies = @(
    foreach ($Product in $Products) {
        [PSCustomObject]@{
            Scope       = "Product"
            Name        = $Product.ProductName
            Id          = $Product.ProductId
            PolicyValue = $Product.PolicyValue
        }
    }
    foreach ($OfferType in $OfferTypes) {
        [PSCustomObject]@{
            Scope       = "OfferType"
            Name        = "$($OfferType.ScopeValue) ($($OfferType.ScopeId))"
            Id          = @($OfferType.ScopeId, $OfferType.ScopeValue) | Where-Object { $KnownOfferTypes -contains $_ } | Select-Object -First 1
            PolicyValue = $OfferType.PolicyValue
        }
    }
)
$Policies | Format-Table -AutoSize | Out-Host
#endregion

# --------------------------------------------------------------------------------------------------
#region Confirm
# Besides "Enabled" there is "OnlyTrialsWithoutPaymentMethod", which still allows self-service trials.
$ActivePolicies = @($Policies | Where-Object { $_.PolicyValue -ne "Disabled" })
if ($ActivePolicies.Count -eq 0) {
    if ($OfferTypesUnknown) {
        Write-Host "[WARNING] Self-Service Purchase is already disabled for all products, but not verified for offer types." -ForegroundColor Yellow
        exit 1
    }
    Write-Host "[INFO] Self-Service Purchase is already disabled for all products and offer types." -ForegroundColor Cyan
    exit 0
}

if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Cyan
}
else {
    $Answer = Read-Host "Disable Self-Service Purchase for $($ActivePolicies.Count) product(s) and offer type(s)? (Y/N)"
    if ($Answer -ne "Y") {
        Write-Host "[INFO] Operation canceled. No changes were made." -ForegroundColor Cyan
        exit 0
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Export Current Values
if (-not $WhatIfPreference) {
    $Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $BackupPath = Join-Path -Path $BackupFolder -ChildPath "M365SelfService-$Timestamp.csv"
    try {
        $Policies | Export-Csv -LiteralPath $BackupPath -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
        Write-Host "[INFO] Exported the current values to '$BackupPath'." -ForegroundColor Cyan
    }
    catch {
        Write-Host "[ERROR] Failed to export the current values. No changes were made: $_" -ForegroundColor Red
        exit 1
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Disable Self-Service Purchase
$FailedCount = 0
foreach ($Policy in $ActivePolicies) {
    if (-not $Policy.Id) {
        Write-Host "[ERROR] Unknown offer type '$($Policy.Name)'. Disable it in the Microsoft 365 admin center." -ForegroundColor Red
        $FailedCount++
        continue
    }
    if (-not $PSCmdlet.ShouldProcess($Policy.Name, "Disable Self-Service Purchase")) {
        continue
    }
    if ($Policy.Scope -eq "OfferType") {
        $Target = @{ OfferType = $Policy.Id }
    }
    else {
        $Target = @{ ProductId = $Policy.Id }
    }
    try {
        Write-Host "[INFO] Disabling Self-Service Purchase for $($Policy.Name)..." -ForegroundColor Cyan
        Update-MSCommerceProductPolicy -PolicyId AllowSelfServicePurchase @Target -Value "Disabled" -ErrorAction Stop | Out-Null
        Write-Host "[SUCCESS] Disabled Self-Service Purchase for $($Policy.Name)." -ForegroundColor Green
    }
    catch {
        Write-Host "[ERROR] Failed to disable Self-Service Purchase for $($Policy.Name): $_" -ForegroundColor Red
        $FailedCount++
    }
}

if ($FailedCount -gt 0) {
    Write-Host "[ERROR] $FailedCount of $($ActivePolicies.Count) product(s) and offer type(s) could not be disabled." -ForegroundColor Red
    exit 1
}
if ($OfferTypesUnknown) {
    exit 1
}
#endregion
