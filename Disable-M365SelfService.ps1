#Requires -Version 5.1

<#
.SYNOPSIS
    Disables Self-Service Purchase for all products in a Microsoft 365 tenant.

.EXAMPLE
    .\Disable-M365SelfService.ps1

    Lists all products and disables Self-Service Purchase after confirmation.

.EXAMPLE
    .\Disable-M365SelfService.ps1 -WhatIf

    Shows for which products Self-Service Purchase would be disabled. The sign-in is still
    required, and a missing module is still installed.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Date:       2026-12-22
    Reference:  MC676124 - https://learn.microsoft.com/en-us/microsoft-365/admin/admin-overview/disable-self-service-purchase?view=o365-worldwide
    Changelog:  v1.0 - Initial version
                v1.1 - Error handling fixed, policies queried only once, module handling aligned, Get-Help fixed
                v1.2 - Script stops if the module cannot be loaded or the policies cannot be read
                v1.3 - Confirmation prompt, -WhatIf support, exit code 1 if a product fails
                v1.4 - Products that still allow trials without payment method are disabled as well
#>

[CmdletBinding(SupportsShouldProcess)]
param()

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
#region Query All Products
try {
    $AllPolicies = @(Get-MSCommerceProductPolicies -PolicyId AllowSelfServicePurchase -ErrorAction Stop)
}
catch {
    Write-Host "[ERROR] Failed to query the product policies: $_" -ForegroundColor Red
    exit 1
}
# An empty or $null result must not be reported as "already disabled" below.
if (-not $AllPolicies) {
    Write-Host "[ERROR] No product policies were returned. The Self-Service Purchase status is unknown." -ForegroundColor Red
    exit 1
}
$AllPolicies | Out-Host
#endregion

# --------------------------------------------------------------------------------------------------
#region Confirm
# Besides "Enabled" there is "OnlyTrialsWithoutPaymentMethod", which still allows self-service trials.
$ActiveProducts = @($AllPolicies | Where-Object { $_.PolicyValue -ne "Disabled" })
if ($ActiveProducts.Count -eq 0) {
    Write-Host "[INFO] Self-Service Purchase is already disabled for all products." -ForegroundColor Cyan
    exit 0
}

if ($WhatIfPreference) {
    Write-Host "[INFO] Running in -WhatIf mode. No changes will actually be made." -ForegroundColor Cyan
}
else {
    $Answer = Read-Host "Disable Self-Service Purchase for $($ActiveProducts.Count) product(s)? (Y/N)"
    if ($Answer -ne "Y") {
        Write-Host "[INFO] Operation canceled. No changes were made." -ForegroundColor Cyan
        exit 0
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Disable Self-Service Purchase
$FailedCount = 0
foreach ($Product in $ActiveProducts) {
    if (-not $PSCmdlet.ShouldProcess($Product.ProductName, "Disable Self-Service Purchase")) {
        continue
    }
    try {
        Write-Host "[INFO] Disabling Self-Service Purchase for $($Product.ProductName)..." -ForegroundColor Cyan
        Update-MSCommerceProductPolicy -PolicyId AllowSelfServicePurchase -ProductId $Product.ProductId -Value "Disabled" -ErrorAction Stop | Out-Null
        Write-Host "[SUCCESS] Disabled Self-Service Purchase for $($Product.ProductName)." -ForegroundColor Green
    }
    catch {
        Write-Host "[ERROR] Failed to disable Self-Service Purchase for $($Product.ProductName): $_" -ForegroundColor Red
        $FailedCount++
    }
}

if ($FailedCount -gt 0) {
    Write-Host "[ERROR] $FailedCount of $($ActiveProducts.Count) product(s) could not be disabled." -ForegroundColor Red
    exit 1
}
#endregion
