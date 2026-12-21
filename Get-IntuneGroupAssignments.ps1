#Requires -Version 5.1

<#
.SYNOPSIS
    Shows all Intune assignments (included and excluded) for an Entra ID group.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High, Claude Opus 5.6
    Credits:    https://timmyit.com/2023/10/09/get-all-assigned-intune-policies-and-apps-from-a-microsoft-entra-group/
    Date:       2026-12-22
    Changelog:  v1.0 - Initial version
                v1.1 - Graph paging, OData escaping, failed queries reported, repeated blocks merged
                v1.2 - Exclusions marked separately, Get-Help fixed
                v1.3 - Script stops if a module cannot be loaded, failed group lookup no longer reported as "not found"
                v1.4 - Permission for scripts added, Microsoft.Graph.Groups no longer required (version conflicts)
#>

[CmdletBinding()]
param()

# --------------------------------------------------------------------------------------------------
#region Functions
function Get-GraphCollection {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri
    )

    $Items = @()
    while ($Uri) {
        $Response = Invoke-MgGraphRequest -Method GET -Uri $Uri -ErrorAction Stop
        $Items += $Response.value
        $Uri = $Response.'@odata.nextLink'
    }
    return $Items
}

function Get-AssignmentResult {
    param(
        [Parameter(Mandatory = $true)]
        [object]$Item,

        [object[]]$Assignments,

        [Parameter(Mandatory = $true)]
        [string]$GroupId
    )

    $GroupAssignment = $Assignments | Where-Object { $_.target.groupId -eq $GroupId } | Select-Object -First 1
    if (-not $GroupAssignment) {
        return
    }

    # Settings Catalog policies expose 'name' instead of 'displayName'.
    $Name = $Item.displayName
    if (-not $Name) {
        $Name = $Item.name
    }

    return [PSCustomObject]@{
        Name     = $Name
        Excluded = $GroupAssignment.target.'@odata.type' -eq "#microsoft.graph.exclusionGroupAssignmentTarget"
    }
}

function Write-AssignmentSection {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,

        [object[]]$Results
    )

    Write-Host "`n$Title" -ForegroundColor Cyan
    if ($Results.Count -eq 0) {
        Write-Host "  (none)" -ForegroundColor DarkGray
        return
    }
    foreach ($Result in $Results | Sort-Object Excluded, Name) {
        if ($Result.Excluded) {
            Write-Host "  $($Result.Name) (excluded)"
        }
        else {
            Write-Host "  $($Result.Name)"
        }
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Input
$GroupName = Read-Host "Please enter Group Name"
#endregion

# --------------------------------------------------------------------------------------------------
#region Module Installation
$RequiredModules = @(
    "Microsoft.Graph.Authentication"
)

foreach ($Module in $RequiredModules) {
    try {
        if (-not (Get-Module -ListAvailable -Name $Module)) {
            Write-Host "[INFO] Installing module: $Module" -ForegroundColor Cyan
            Install-Module -Name $Module -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
        }
        Import-Module -Name $Module -Force -ErrorAction Stop
    }
    catch {
        Write-Host "[ERROR] Failed to install or import module '$Module': $_" -ForegroundColor Red
        exit 1
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Connect to Microsoft Graph
try {
    Write-Host "[INFO] Connecting to Microsoft Graph - please check for an authentication window." -ForegroundColor Cyan
    Connect-MgGraph -Scopes @(
        "Group.Read.All",
        "DeviceManagementManagedDevices.Read.All",
        "DeviceManagementServiceConfig.Read.All",
        "DeviceManagementApps.Read.All",
        "DeviceManagementConfiguration.Read.All",
        "DeviceManagementScripts.Read.All"
    ) -NoWelcome -ErrorAction Stop
    Write-Host "[SUCCESS] Connected to Microsoft Graph." -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] Failed to connect to Microsoft Graph: $_" -ForegroundColor Red
    exit 1
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Find Group
# OData string literals escape a single quote by doubling it.
$EscapedGroupName = $GroupName.Replace("'", "''")
$GroupFilter = [uri]::EscapeDataString("displayName eq '$EscapedGroupName'")
$GroupUri = 'https://graph.microsoft.com/v1.0/groups?$select=id,displayName&$filter=' + $GroupFilter
try {
    $Groups = @(Get-GraphCollection -Uri $GroupUri)
}
catch {
    Write-Host "[ERROR] Failed to look up group '$GroupName': $_" -ForegroundColor Red
    Disconnect-MgGraph | Out-Null
    exit 1
}
if ($Groups.Count -eq 0) {
    Write-Host "[ERROR] Group '$GroupName' not found." -ForegroundColor Red
    Disconnect-MgGraph | Out-Null
    exit 1
}
if ($Groups.Count -gt 1) {
    Write-Host "[ERROR] Found $($Groups.Count) groups matching '$GroupName'. Please use a unique name." -ForegroundColor Red
    Disconnect-MgGraph | Out-Null
    exit 1
}
$Group = $Groups[0]
Write-Host "`nIntune assignments for group: $($Group.displayName)" -ForegroundColor Cyan
#endregion

# --------------------------------------------------------------------------------------------------
#region Policies, Apps and Profiles
$Sections = [ordered]@{
    "Device Compliance Policies"     = 'https://graph.microsoft.com/beta/deviceManagement/deviceCompliancePolicies?$expand=assignments'
    # $select reduces the payload of mobileApps, the largest endpoint in this script.
    "Applications"                   = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName&$expand=assignments'
    "App Configuration Policies"     = 'https://graph.microsoft.com/beta/deviceAppManagement/targetedManagedAppConfigurations?$expand=assignments'
    "iOS App Protection"             = 'https://graph.microsoft.com/beta/deviceAppManagement/iosManagedAppProtections?$expand=assignments'
    "Android App Protection"         = 'https://graph.microsoft.com/beta/deviceAppManagement/androidManagedAppProtections?$expand=assignments'
    "Windows App Protection"         = 'https://graph.microsoft.com/beta/deviceAppManagement/windowsManagedAppProtections?$expand=assignments'
    "Windows Information Protection" = 'https://graph.microsoft.com/beta/deviceAppManagement/mdmWindowsInformationProtectionPolicies?$expand=assignments'
    "Settings Catalog Policies"      = 'https://graph.microsoft.com/beta/deviceManagement/configurationPolicies?$expand=assignments'
    "Device Configurations"          = 'https://graph.microsoft.com/beta/deviceManagement/deviceConfigurations?$expand=assignments'
    "Group Policy Configurations"    = 'https://graph.microsoft.com/beta/deviceManagement/groupPolicyConfigurations?$expand=assignments'
    "Mobile App Configurations"      = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileAppConfigurations?$expand=assignments'
    "Autopilot Deployment Profiles"  = 'https://graph.microsoft.com/beta/deviceManagement/windowsAutopilotDeploymentProfiles?$expand=assignments'
}

foreach ($Section in $Sections.GetEnumerator()) {
    try {
        $Results = @(foreach ($Item in Get-GraphCollection -Uri $Section.Value) {
            Get-AssignmentResult -Item $Item -Assignments $Item.assignments -GroupId $Group.id
        })
        Write-AssignmentSection -Title $Section.Key -Results $Results
    }
    catch {
        Write-Host "`n[WARNING] Failed to query $($Section.Key): $_" -ForegroundColor Yellow
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Scripts
$ScriptSections = [ordered]@{
    "Remediation Scripts" = "https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts"
    "Platform Scripts"    = "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts"
}

foreach ($Section in $ScriptSections.GetEnumerator()) {
    try {
        $Results = @(foreach ($Script in Get-GraphCollection -Uri $Section.Value) {
            $Assignments = Get-GraphCollection -Uri "$($Section.Value)/$($Script.id)/assignments"
            Get-AssignmentResult -Item $Script -Assignments $Assignments -GroupId $Group.id
        })
        Write-AssignmentSection -Title $Section.Key -Results $Results
    }
    catch {
        Write-Host "`n[WARNING] Failed to query $($Section.Key): $_" -ForegroundColor Yellow
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Disconnect from Microsoft Graph
Disconnect-MgGraph | Out-Null
Write-Host "`n[INFO] Disconnected from Microsoft Graph." -ForegroundColor Cyan
#endregion
