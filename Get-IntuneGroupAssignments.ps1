#Requires -Version 5.1

<#
.SYNOPSIS
    Shows the direct Intune assignments (included and excluded) of an Entra ID group.

.DESCRIPTION
    Lists policies, apps, scripts, update profiles, enrollment configurations and Autopilot profiles
    that are assigned to the group itself.

    Assignments to "All users", "All devices" and to groups that contain this group are not listed,
    although they also apply to its members. An empty result does not prove that a group is unused.

    A Microsoft Graph session that is already open in this window is used if it has all required
    permissions, and stays open. The exit code is 1 if a section could not be queried.

.NOTES
    Author:     ChrisK, Claude Opus 5.5 High, Claude Opus 5.6
    Credits:    https://timmyit.com/2023/10/09/get-all-assigned-intune-policies-and-apps-from-a-microsoft-entra-group/
    Date:       2026-12-28
    Changelog:  v1.0 - Initial version
                v1.1 - Graph paging, OData escaping, failed queries reported, repeated blocks merged
                v1.2 - Exclusions marked separately, Get-Help fixed
                v1.3 - Script stops if a module cannot be loaded, failed group lookup no longer reported as "not found"
                v1.4 - Permission for scripts added, Microsoft.Graph.Groups no longer required (version conflicts)
                v1.5 - Update profiles, enrollment configurations and macOS scripts added, limits of the result shown,
                       exit code 1 if a section fails, fewer permissions, existing Graph session kept
                v1.6 - Quality update policies (hotpatch) added, outdated Graph module is no longer used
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

function Disconnect-OwnSession {
    if ($IsOwnSession) {
        Disconnect-MgGraph | Out-Null
        Write-Host "`n[INFO] Disconnected from Microsoft Graph." -ForegroundColor Cyan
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
    # Older versions lack the parameter -NoWelcome of Connect-MgGraph.
    @{ Name = "Microsoft.Graph.Authentication"; MinimumVersion = "2.4.0" }
)

foreach ($Module in $RequiredModules) {
    try {
        $InstalledVersions = @(Get-Module -ListAvailable -Name $Module.Name | Where-Object { $_.Version -ge [version]$Module.MinimumVersion })
        if ($InstalledVersions.Count -eq 0) {
            Write-Host "[INFO] Installing module: $($Module.Name) ($($Module.MinimumVersion) or later)" -ForegroundColor Cyan
            Install-Module -Name $Module.Name -MinimumVersion $Module.MinimumVersion -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
        }
        Import-Module -Name $Module.Name -MinimumVersion $Module.MinimumVersion -Force -ErrorAction Stop
    }
    catch {
        Write-Host "[ERROR] Failed to install or import module '$($Module.Name)': $_" -ForegroundColor Red
        exit 1
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Connect to Microsoft Graph
$RequiredScopes = @(
    "GroupMember.Read.All",
    "DeviceManagementServiceConfig.Read.All",
    "DeviceManagementApps.Read.All",
    "DeviceManagementConfiguration.Read.All",
    "DeviceManagementScripts.Read.All"
)

try {
    $Context = Get-MgContext -ErrorAction Stop
    $MissingScopes = @($RequiredScopes | Where-Object { $Context.Scopes -notcontains $_ })
    $IsOwnSession = $MissingScopes.Count -gt 0
    if ($IsOwnSession) {
        if ($Context) {
            Write-Host "[WARNING] The open Microsoft Graph session lacks permissions and is replaced in this window." -ForegroundColor Yellow
        }
        Write-Host "[INFO] Connecting to Microsoft Graph - please check for an authentication window." -ForegroundColor Cyan
        # The scope Process keeps the sign-in of other PowerShell windows, which Disconnect-MgGraph would clear otherwise.
        Connect-MgGraph -Scopes $RequiredScopes -ContextScope Process -NoWelcome -ErrorAction Stop
        Write-Host "[SUCCESS] Connected to Microsoft Graph." -ForegroundColor Green
    }
    else {
        Write-Host "[INFO] Using the open Microsoft Graph session of $($Context.Account) (tenant $($Context.TenantId))." -ForegroundColor Cyan
    }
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
    Disconnect-OwnSession
    exit 1
}
if ($Groups.Count -eq 0) {
    Write-Host "[ERROR] Group '$GroupName' not found." -ForegroundColor Red
    Disconnect-OwnSession
    exit 1
}
if ($Groups.Count -gt 1) {
    Write-Host "[ERROR] Found $($Groups.Count) groups matching '$GroupName'. Please use a unique name." -ForegroundColor Red
    Disconnect-OwnSession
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

$FailedCount = 0
foreach ($Section in $Sections.GetEnumerator()) {
    try {
        $Results = @(foreach ($Item in Get-GraphCollection -Uri $Section.Value) {
            Get-AssignmentResult -Item $Item -Assignments $Item.assignments -GroupId $Group.id
        })
        Write-AssignmentSection -Title $Section.Key -Results $Results
    }
    catch {
        Write-Host "`n[WARNING] Failed to query $($Section.Key): $_" -ForegroundColor Yellow
        $FailedCount++
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Scripts, Update Profiles and Enrollment
# Microsoft documents the assignments of these types only as a separate request per item.
$DetailSections = [ordered]@{
    "Remediation Scripts"       = "https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts"
    "Platform Scripts"          = "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts"
    "macOS Shell Scripts"       = "https://graph.microsoft.com/beta/deviceManagement/deviceShellScripts"
    "macOS Custom Attributes"   = "https://graph.microsoft.com/beta/deviceManagement/deviceCustomAttributeShellScripts"
    "Feature Update Profiles"   = "https://graph.microsoft.com/beta/deviceManagement/windowsFeatureUpdateProfiles"
    "Quality Update Profiles"   = "https://graph.microsoft.com/beta/deviceManagement/windowsQualityUpdateProfiles"
    # Separate type from the profiles above, contains the hotpatch setting.
    "Quality Update Policies"   = "https://graph.microsoft.com/beta/deviceManagement/windowsQualityUpdatePolicies"
    "Driver Update Profiles"    = "https://graph.microsoft.com/beta/deviceManagement/windowsDriverUpdateProfiles"
    "Enrollment Configurations" = "https://graph.microsoft.com/beta/deviceManagement/deviceEnrollmentConfigurations"
}

foreach ($Section in $DetailSections.GetEnumerator()) {
    try {
        $Results = @(foreach ($Item in Get-GraphCollection -Uri $Section.Value) {
            $Assignments = Get-GraphCollection -Uri "$($Section.Value)/$($Item.id)/assignments"
            Get-AssignmentResult -Item $Item -Assignments $Assignments -GroupId $Group.id
        })
        Write-AssignmentSection -Title $Section.Key -Results $Results
    }
    catch {
        Write-Host "`n[WARNING] Failed to query $($Section.Key): $_" -ForegroundColor Yellow
        $FailedCount++
    }
}
#endregion

# --------------------------------------------------------------------------------------------------
#region Summary
Disconnect-OwnSession
Write-Host "`n[INFO] Only direct assignments are listed. Assignments to 'All users', 'All devices' and parent groups are not included." -ForegroundColor Cyan
if ($FailedCount -gt 0) {
    Write-Host "[ERROR] $FailedCount section(s) could not be queried. The result is incomplete." -ForegroundColor Red
    exit 1
}
#endregion
