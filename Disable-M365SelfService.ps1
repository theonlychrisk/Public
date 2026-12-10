#Requires -Version 5.1

<#
.SYNOPSIS
    Disables Self-Service Purchase for all products in a Microsoft 365 tenant.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High
    Date:       2026-12-10
    Reference:  MC676124 - https://learn.microsoft.com/en-us/microsoft-365/admin/admin-overview/disable-self-service-purchase?view=o365-worldwide
    Changelog:  v1.0 - Initial version
                v1.1 - Error handling fixed, policies queried only once, module handling aligned, Get-Help fixed
                v1.2 - Script stops if the module cannot be loaded or the policies cannot be read
#>

[CmdletBinding()]
param()

# --------------------------------------------------------------------------------------------------
#region Module Installation
$ModuleName = "MSCommerce"
try {
    if (-not (Get-Module -ListAvailable -Name $ModuleName)) {
        Write-Host "[INFO] Installing module: $ModuleName" -ForegroundColor Cyan
        Install-Module -Name $ModuleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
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
#region Disable Self-Service Purchase
$EnabledProducts = @($AllPolicies | Where-Object { $_.PolicyValue -eq "Enabled" })
if ($EnabledProducts.Count -eq 0) {
    Write-Host "[INFO] Self-Service Purchase is already disabled for all products." -ForegroundColor Cyan
}
foreach ($Product in $EnabledProducts) {
    try {
        Write-Host "[INFO] Disabling Self-Service Purchase for $($Product.ProductName)..." -ForegroundColor Cyan
        Update-MSCommerceProductPolicy -PolicyId AllowSelfServicePurchase -ProductId $Product.ProductId -Value "Disabled" -ErrorAction Stop
        Write-Host "[SUCCESS] Disabled Self-Service Purchase for $($Product.ProductName)." -ForegroundColor Green
    }
    catch {
        Write-Host "[ERROR] Failed to disable Self-Service Purchase for $($Product.ProductName): $_" -ForegroundColor Red
    }
}
#endregion
