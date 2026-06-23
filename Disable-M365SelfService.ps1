#Requires -Version 5.1
<#
.SYNOPSIS
    Disables Self-Service Purchase for all products in a Microsoft 365 tenant.

.NOTES
    Author:     Christian Kumpfmueller, Claude Sonnet 4.6 High
    Date:       2026-06-23
    Reference:  MC676124 - https://learn.microsoft.com/en-us/microsoft-365/admin/admin-overview/disable-self-service-purchase?view=o365-worldwide
    Changelog:  v1.0 - Initial version
#>

# --- Module Installation ---
$moduleName = "MSCommerce"
$installedModule = Get-InstalledModule -Name $moduleName -ErrorAction SilentlyContinue
if ($installedModule) {
    Write-Host "[INFO] Updating module: $moduleName" -ForegroundColor Yellow
    Update-Module -Name $moduleName
}
else {
    Write-Host "[INFO] Installing module: $moduleName" -ForegroundColor Yellow
    Install-Module -Name $moduleName -Force -Scope CurrentUser -SkipPublisherCheck
}
Import-Module -Name $moduleName -Force

# --- Connect to MSCommerce ---
Connect-MSCommerce 

# --- Query All Products ---
Get-MSCommerceProductPolicies -PolicyId AllowSelfServicePurchase

# --- Disable Self-Service Purchase ---
$AllEnabledSelfServiceProducts = @(Get-MSCommerceProductPolicies -PolicyId AllowSelfServicePurchase | Where-Object { $_.PolicyValue -eq "Enabled" })
foreach ($EnabledSelfServiceProduct in $AllEnabledSelfServiceProducts) {
    try {
        Write-Host "[INFO] $($EnabledSelfServiceProduct.ProductName) will be disabled for Self-Service Purchase..." -ForegroundColor Yellow
        Update-MSCommerceProductPolicy -PolicyId AllowSelfServicePurchase -ProductId $($EnabledSelfServiceProduct.ProductId) -Value "Disabled"
        Write-Host "[SUCCESS] Disabled Self-Service Purchase for $($EnabledSelfServiceProduct.ProductName)" -ForegroundColor Green
    }
    catch {
        Write-Host "[ERROR] Failed to disable Self-Service Purchase for $($EnabledSelfServiceProduct.ProductName): $_" -ForegroundColor Red
    }
}
