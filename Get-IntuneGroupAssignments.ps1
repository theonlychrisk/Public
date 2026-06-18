#Requires -Version 5.1
<#
.SYNOPSIS
    Shows all Intune assignments for an Entra ID group.

.NOTES
    Author:     Christian Kumpfmueller, Claude Sonnet 4.6 High
    Credits:    https://timmyit.com/2023/10/09/get-all-assigned-intune-policies-and-apps-from-a-microsoft-entra-group/
    Date:       2026-06-18
    Changelog:  v1.0 - Initial version
#>

$GroupName = Read-Host 'Please enter Group Name'

# --- Module Installation ---
$RequiredModules = @(
    'Microsoft.Graph.DeviceManagement',
    'Microsoft.Graph.Groups'
)

foreach ($Module in $RequiredModules) {
    if (-not (Get-Module -ListAvailable -Name $Module)) {
        Write-Host "[INFO] Installing module: $Module" -ForegroundColor Yellow
        Install-Module -Name $Module -Force -AllowClobber
        Write-Host "[INFO] Installed module: $Module" -ForegroundColor Yellow
    }
    Import-Module -Name $Module -Force
}

# --- Connect to Microsoft Graph ---
try {
    Write-Host '[INFO] Connecting to Microsoft Graph - please check for an authentication window.' -ForegroundColor Yellow
    Connect-MgGraph -Scopes @(
        'Group.Read.All',
        'DeviceManagementManagedDevices.Read.All',
        'DeviceManagementServiceConfig.Read.All',
        'DeviceManagementApps.Read.All',
        'DeviceManagementConfiguration.Read.All'
    ) -NoWelcome
    Write-Host '[INFO] Connected to Microsoft Graph.' -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] Failed to connect to Microsoft Graph: $_" -ForegroundColor Red
    exit
}

$Group = Get-MgGroup -Filter "DisplayName eq '$GroupName'"
if (-not $Group) {
    Write-Host "[ERROR] Group '$GroupName' not found." -ForegroundColor Red
    try { Disconnect-MgGraph | Out-Null } catch {}
    return
}
if ($Group.Count -gt 1) {
    Write-Host "[ERROR] Found $($Group.Count) groups matching '$GroupName'. Please use a unique name." -ForegroundColor Red
    try { Disconnect-MgGraph | Out-Null } catch {}
    return
}

# --- Device Compliance Policies ---
$Policies = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceCompliancePolicies?$expand=Assignments').Value |
    Where-Object { $_.assignments.target.groupId -contains $Group.Id }

Write-Host "`nDevice Compliance Policies assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
if ($Policies.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
foreach ($Policy in $Policies) {
    Write-Host "  $($Policy.DisplayName)" -ForegroundColor Yellow
}

# --- Applications ---
# $select reduces payload size — mobileApps is the largest endpoint in this script
$Apps = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName&$expand=Assignments').Value |
    Where-Object { $_.assignments.target.groupId -contains $Group.Id }

Write-Host "`nApplications assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
if ($Apps.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
foreach ($App in $Apps) {
    Write-Host "  $($App.DisplayName)" -ForegroundColor Yellow
}

# --- App Configuration Policies ---
$AppConfigs = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceAppManagement/targetedManagedAppConfigurations?$expand=Assignments').Value |
    Where-Object { $_.assignments.target.groupId -contains $Group.Id }

Write-Host "`nApp Configuration Policies assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
if ($AppConfigs.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
foreach ($AppConfig in $AppConfigs) {
    Write-Host "  $($AppConfig.DisplayName)" -ForegroundColor Yellow
}

# --- App Protection Policies ---
$AppProtectionUris = [ordered]@{
    'iOS App Protection'             = 'https://graph.microsoft.com/beta/deviceAppManagement/iosManagedAppProtections?$expand=Assignments'
    'Android App Protection'         = 'https://graph.microsoft.com/beta/deviceAppManagement/androidManagedAppProtections?$expand=Assignments'
    'Windows App Protection'         = 'https://graph.microsoft.com/beta/deviceAppManagement/windowsManagedAppProtections?$expand=Assignments'
    'Windows Information Protection' = 'https://graph.microsoft.com/beta/deviceAppManagement/mdmWindowsInformationProtectionPolicies?$expand=Assignments'
}

foreach ($Entry in $AppProtectionUris.GetEnumerator()) {
    $MatchedPolicies = (Invoke-MgGraphRequest -Method GET -Uri $Entry.Value -ErrorAction SilentlyContinue).Value |
        Where-Object { $_.assignments.target.groupId -contains $Group.Id }

    Write-Host "`n$($Entry.Key) assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
    if ($MatchedPolicies.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
    foreach ($Policy in $MatchedPolicies) {
        Write-Host "  $($Policy.DisplayName)" -ForegroundColor Yellow
    }
}

# --- Device Configuration ---
$DeviceConfigUris = [ordered]@{
    'Settings Catalog Policies'   = 'https://graph.microsoft.com/beta/deviceManagement/configurationPolicies?$expand=Assignments'
    'Device Configurations'       = 'https://graph.microsoft.com/beta/deviceManagement/deviceConfigurations?$expand=Assignments'
    'Group Policy Configurations' = 'https://graph.microsoft.com/beta/deviceManagement/groupPolicyConfigurations?$expand=Assignments'
    'Mobile App Configurations'   = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileAppConfigurations?$expand=Assignments'
}

foreach ($Entry in $DeviceConfigUris.GetEnumerator()) {
    $Configs = (Invoke-MgGraphRequest -Method GET -Uri $Entry.Value -ErrorAction SilentlyContinue).Value |
        Where-Object { $_.assignments.target.groupId -contains $Group.Id }

    Write-Host "`n$($Entry.Key) assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
    if ($Configs.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
    foreach ($Config in $Configs) {
        # Settings Catalog policies expose 'name' instead of 'displayName'
        Write-Host "  $(if ($null -ne $Config.DisplayName) { $Config.DisplayName } else { $Config.Name })" -ForegroundColor Yellow
    }
}

# --- Remediation Scripts ---
$AllRemediationScripts = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts').Value

Write-Host "`nRemediation Scripts assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
$FoundAny = $false
foreach ($Script in $AllRemediationScripts) {
    $Assignments = (Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts/$($Script.Id)/assignments").Value
    if ($Assignments.target.groupId -contains $Group.Id) {
        Write-Host "  $($Script.DisplayName)" -ForegroundColor Yellow
        $FoundAny = $true
    }
}
if (-not $FoundAny) { Write-Host '  (none)' -ForegroundColor DarkGray }

# --- Platform Scripts (PowerShell / Shell) ---
$AllPlatformScripts = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts').Value

Write-Host "`nPlatform Scripts assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
$FoundAny = $false
foreach ($Script in $AllPlatformScripts) {
    $Assignments = (Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$($Script.Id)/assignments").Value
    if ($Assignments.target.groupId -contains $Group.Id) {
        Write-Host "  $($Script.DisplayName)" -ForegroundColor Yellow
        $FoundAny = $true
    }
}
if (-not $FoundAny) { Write-Host '  (none)' -ForegroundColor DarkGray }

# --- Windows Autopilot Deployment Profiles ---
$AllAutopilotProfiles = (Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/beta/deviceManagement/windowsAutopilotDeploymentProfiles?$expand=Assignments').Value |
    Where-Object { $_.assignments.target.groupId -contains $Group.Id }

Write-Host "`nAutopilot Deployment Profiles assigned to: $($Group.DisplayName)" -ForegroundColor Cyan
if ($AllAutopilotProfiles.Count -eq 0) { Write-Host '  (none)' -ForegroundColor DarkGray }
foreach ($Profile in $AllAutopilotProfiles) {
    Write-Host "  $($Profile.DisplayName)" -ForegroundColor Yellow
}

# --- Disconnect from Microsoft Graph ---
try {
    Disconnect-MgGraph | Out-Null
    Write-Host '[INFO] Disconnected from Microsoft Graph.' -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] Failed to disconnect from Microsoft Graph: $_" -ForegroundColor Red
}
