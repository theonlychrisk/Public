# Runs copies of the scripts in the Pester test drive. Commands that change the system or connect to a
# tenant are replaced by mocks, and HKLM:\SOFTWARE is replaced by the temporary registry drive of Pester.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseDeclaredVarsMoreThanAssignments", "")]
param()

BeforeAll {
    $RepoRoot = Split-Path -Path $PSScriptRoot -Parent

    function Invoke-ScriptCopy {
        param(
            [string]$Name,
            [hashtable]$Parameters = @{}
        )

        # Without the #Requires lines, the copies also run without administrator rights.
        $Content = (Get-Content -Path (Join-Path -Path $RepoRoot -ChildPath $Name) -Raw) -replace "(?m)^#Requires.*$", ""
        $Content = $Content.Replace("HKLM:\SOFTWARE", "TestRegistry:\SOFTWARE")
        $Copy = Join-Path -Path $TestDrive -ChildPath $Name
        Set-Content -LiteralPath $Copy -Value $Content -Encoding UTF8

        $global:LASTEXITCODE = 0
        $Output = & $Copy @Parameters 6>&1 | Out-String -Width 500
        return [PSCustomObject]@{ Output = $Output; ExitCode = $global:LASTEXITCODE }
    }

    # The modules are not installed on the build server, and mocks need an existing command.
    function Connect-MSCommerce { [CmdletBinding()] param() throw "Not mocked" }
    function Get-MSCommerceProductPolicies { [CmdletBinding()] param($PolicyId, $Scope) throw "Not mocked" }
    function Update-MSCommerceProductPolicy { [CmdletBinding()] param($PolicyId, $ProductId, $OfferType, $Value) throw "Not mocked" }
    function Get-MgContext { [CmdletBinding()] param() throw "Not mocked" }
    function Connect-MgGraph { [CmdletBinding()] param($Scopes, $ContextScope, [switch]$NoWelcome) throw "Not mocked" }
    function Disconnect-MgGraph { [CmdletBinding()] param() throw "Not mocked" }
    function Invoke-MgGraphRequest { [CmdletBinding()] param($Method, $Uri) throw "Not mocked" }

    Mock Out-Host { }
    Mock Install-Module { throw "Install-Module must not be called" }
    Mock Import-Module { }
}

Describe "Disable-M365SelfService.ps1" {
    BeforeAll {
        $BackupFolder = Join-Path -Path $TestDrive -ChildPath "Backup"
        $Parameters = @{ BackupFolder = $BackupFolder }

        function New-Product {
            param($Id, $PolicyValue)
            [PSCustomObject]@{ ProductName = "Product $Id"; ProductId = $Id; PolicyValue = $PolicyValue }
        }
        function New-OfferType {
            param($ScopeId, $ScopeValue, $PolicyValue)
            [PSCustomObject]@{ Scope = "OfferType"; ScopeId = $ScopeId; ScopeValue = $ScopeValue; PolicyValue = $PolicyValue }
        }
    }

    BeforeEach {
        Remove-Item -Path $BackupFolder -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path $BackupFolder -ItemType Directory | Out-Null
        $ProductResult = @((New-Product "P1" "Enabled"), (New-Product "P2" "OnlyTrialsWithoutPaymentMethod"), (New-Product "P3" "Disabled"))
        $OfferTypeResult = @((New-OfferType "SaaS" "Software as a Service" "Enabled"), (New-OfferType "1" "POWERBIVISUALS" "Enabled"))
        Mock Get-Module { [PSCustomObject]@{ Name = "MSCommerce" } }
        Mock Connect-MSCommerce { }
        Mock Get-MSCommerceProductPolicies { $ProductResult }
        Mock Get-MSCommerceProductPolicies { $OfferTypeResult } -ParameterFilter { $Scope -eq "OfferType" }
        Mock Update-MSCommerceProductPolicy { }
        Mock Read-Host { "Y" }
    }

    It "disables active products and offer types, but not those already disabled" {
        $Result = Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters
        $Result.ExitCode | Should -Be 0
        Should -Invoke Update-MSCommerceProductPolicy -Times 4 -Exactly
        Should -Invoke Update-MSCommerceProductPolicy -Times 1 -Exactly -ParameterFilter { $ProductId -eq "P1" -and $Value -eq "Disabled" }
        Should -Invoke Update-MSCommerceProductPolicy -Times 1 -Exactly -ParameterFilter { $ProductId -eq "P2" -and $Value -eq "Disabled" }
        Should -Invoke Update-MSCommerceProductPolicy -Times 1 -Exactly -ParameterFilter { $OfferType -eq "SaaS" }
        Should -Invoke Update-MSCommerceProductPolicy -Times 1 -Exactly -ParameterFilter { $OfferType -eq "POWERBIVISUALS" }
    }

    It "exports the previous values before the first change" {
        Mock Update-MSCommerceProductPolicy {
            if (-not (Get-ChildItem -Path $BackupFolder)) { throw "No export" }
        }
        (Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters).ExitCode | Should -Be 0
        $Rows = @(Import-Csv -Path (Get-ChildItem -Path $BackupFolder).FullName)
        $Rows.Count | Should -Be 5
        ($Rows | Where-Object { $_.Id -eq "P2" }).PolicyValue | Should -Be "OnlyTrialsWithoutPaymentMethod"
        ($Rows | Where-Object { $_.Id -eq "SaaS" }).Scope | Should -Be "OfferType"
    }

    It "changes nothing if the export fails" {
        $Result = Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters @{ BackupFolder = "$TestDrive\Missing" }
        $Result.ExitCode | Should -Be 1
        Should -Invoke Update-MSCommerceProductPolicy -Times 0 -Exactly
    }

    It "changes nothing with -WhatIf or without confirmation" {
        (Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters ($Parameters + @{ WhatIf = $true })).ExitCode | Should -Be 0
        Mock Read-Host { "N" }
        (Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters).ExitCode | Should -Be 0
        Should -Invoke Update-MSCommerceProductPolicy -Times 0 -Exactly
        Get-ChildItem -Path $BackupFolder | Should -BeNullOrEmpty
    }

    It "does not report success if the offer types are unknown" {
        $ProductResult = @(New-Product "P3" "Disabled")
        $OfferTypeResult = @()
        $Result = Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "not verified for offer types"
    }

    It "reports an offer type with an unknown ID" {
        $OfferTypeResult = @(New-OfferType "X" "Something new" "Enabled")
        $Result = Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "Unknown offer type 'Something new \(X\)'"
        Should -Invoke Update-MSCommerceProductPolicy -Times 2 -Exactly
    }

    It "continues after a failed update and exits with 1" {
        Mock Update-MSCommerceProductPolicy { throw "Simulated" } -ParameterFilter { $ProductId -eq "P1" }
        $Result = Invoke-ScriptCopy -Name "Disable-M365SelfService.ps1" -Parameters $Parameters
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "1 of 4"
        Should -Invoke Update-MSCommerceProductPolicy -Times 4 -Exactly
    }
}

Describe "Enable-WindowsInsiderBuilds.ps1" {
    BeforeAll {
        $PolicyRoot = "TestRegistry:\SOFTWARE\Policies\Microsoft\Windows"
    }

    BeforeEach {
        Remove-Item -Path "TestRegistry:\SOFTWARE" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "$PolicyRoot\DataCollection" -Force | Out-Null
        New-ItemProperty -Path "$PolicyRoot\DataCollection" -Name "AllowTelemetry" -Value 1 -PropertyType DWord | Out-Null
        Mock Restart-Service { }
        Mock Read-Host { "2" }
    }

    It "sets the policy values and mentions the diagnostic data level" {
        $Result = Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1"
        $Result.ExitCode | Should -Be 0
        $Result.Output | Should -Match "diagnostic data level"
        $Update = Get-ItemProperty -Path "$PolicyRoot\WindowsUpdate"
        $Update.ManagePreviewBuildsPolicyValue | Should -Be 2
        $Update.BranchReadinessLevel | Should -Be 4
        (Get-ItemProperty -Path "$PolicyRoot\DataCollection").AllowTelemetry | Should -Be 3
    }

    It "restores the values from before the first run with -Undo" {
        Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1" | Out-Null
        Mock Read-Host { "3" }
        Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1" | Out-Null
        (Get-ItemProperty -Path "$PolicyRoot\WindowsUpdate").BranchReadinessLevel | Should -Be 8

        (Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1" -Parameters @{ Undo = $true }).ExitCode | Should -Be 0
        (Get-ItemProperty -Path "$PolicyRoot\DataCollection").AllowTelemetry | Should -Be 1
        (Get-Item -Path "$PolicyRoot\DataCollection").GetValueKind("AllowTelemetry") | Should -Be "DWord"
        (Get-Item -Path "$PolicyRoot\WindowsUpdate").GetValueNames() | Should -BeNullOrEmpty
        (Get-Item -Path "$PolicyRoot\PreviewBuilds").GetValueNames() | Should -BeNullOrEmpty

        # The saved values are used up, so a second undo has nothing to restore.
        (Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1" -Parameters @{ Undo = $true }).ExitCode | Should -Be 1
    }

    It "changes nothing with -WhatIf or an invalid choice" {
        (Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1" -Parameters @{ WhatIf = $true }).ExitCode | Should -Be 0
        Mock Read-Host { "9" }
        (Invoke-ScriptCopy -Name "Enable-WindowsInsiderBuilds.ps1").ExitCode | Should -Be 1
        (Get-ItemProperty -Path "$PolicyRoot\DataCollection").AllowTelemetry | Should -Be 1
        Test-Path -Path "$PolicyRoot\WindowsUpdate" | Should -BeFalse
        Test-Path -Path "TestRegistry:\SOFTWARE\Enable-WindowsInsiderBuilds" | Should -BeFalse
        Should -Invoke Restart-Service -Times 0 -Exactly
    }
}

Describe "Get-IntuneGroupAssignments.ps1" {
    BeforeEach {
        $AllScopes = @("GroupMember.Read.All", "DeviceManagementServiceConfig.Read.All", "DeviceManagementApps.Read.All",
            "DeviceManagementConfiguration.Read.All", "DeviceManagementScripts.Read.All")
        $FailingUri = "none"
        Mock Get-Module { [PSCustomObject]@{ Name = "Microsoft.Graph.Authentication"; Version = [version]"2.4.0" } }
        Mock Read-Host { "R&D O'Neil" }
        Mock Get-MgContext { }
        Mock Connect-MgGraph { }
        Mock Disconnect-MgGraph { }
        Mock Invoke-MgGraphRequest {
            $Included = @{ target = @{ groupId = "G1"; "@odata.type" = "#microsoft.graph.groupAssignmentTarget" } }
            $Excluded = @{ target = @{ groupId = "G1"; "@odata.type" = "#microsoft.graph.exclusionGroupAssignmentTarget" } }
            $Other = @{ target = @{ groupId = "G2"; "@odata.type" = "#microsoft.graph.groupAssignmentTarget" } }
            if ($Uri -like "*$FailingUri*") { throw "Simulated" }
            if ($Uri -like "*/groups?*") { return @{ value = @(@{ id = "G1"; displayName = "R&D O'Neil" }) } }
            if ($Uri -like "*/F1/assignments") { return @{ value = @($Included) } }
            if ($Uri -like "*/windowsFeatureUpdateProfiles") { return @{ value = @(@{ id = "F1"; displayName = "Feature update" }) } }
            if ($Uri -like "*page2") { return @{ value = @(@{ displayName = "Second page"; assignments = @($Excluded) }) } }
            if ($Uri -like "*/mobileApps?*") {
                return @{
                    value             = @(@{ displayName = "First page"; assignments = @($Included) }, @{ displayName = "Unrelated"; assignments = @($Other) })
                    "@odata.nextLink" = "https://graph.microsoft.com/page2"
                }
            }
            return @{ value = @() }
        }
    }

    It "lists direct assignments from all pages and names the limits of the result" {
        $Result = Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1"
        $Result.ExitCode | Should -Be 0
        $Result.Output | Should -Match "First page"
        $Result.Output | Should -Match "Second page \(excluded\)"
        $Result.Output | Should -Match "Feature update"
        $Result.Output | Should -Not -Match "Unrelated"
        $Result.Output | Should -Match "Only direct assignments are listed"
        # PowerShell 7 also encodes the single quotes (%27), which has the same meaning in a URL.
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Uri.Replace("%27", "'") -like "*displayName%20eq%20'R%26D%20O''Neil'" }
    }

    It "lists quality update policies" {
        Mock Invoke-MgGraphRequest { @{ value = @(@{ id = "Q1"; displayName = "Hotpatch policy" }) } } -ParameterFilter { $Uri -like "*/windowsQualityUpdatePolicies" }
        Mock Invoke-MgGraphRequest { @{ value = @(@{ target = @{ groupId = "G1" } }) } } -ParameterFilter { $Uri -like "*/windowsQualityUpdatePolicies/Q1/assignments" }
        (Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1").Output | Should -Match "Hotpatch policy"
    }

    It "installs the module if only an older version is available" {
        Mock Get-Module { [PSCustomObject]@{ Name = "Microsoft.Graph.Authentication"; Version = [version]"2.2.0" } }
        Mock Install-Module { }
        (Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1").ExitCode | Should -Be 0
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $MinimumVersion -eq "2.4.0" }
        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter { $MinimumVersion -eq "2.4.0" }
    }

    It "exits with 1 if a section fails" {
        $FailingUri = "configurationPolicies"
        $Result = Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1"
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "The result is incomplete"
        Should -Invoke Disconnect-MgGraph -Times 1 -Exactly
    }

    It "opens its own session for this window only and closes it" {
        Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1" | Out-Null
        Should -Invoke Connect-MgGraph -Times 1 -Exactly -ParameterFilter { $ContextScope -eq "Process" }
        Should -Invoke Disconnect-MgGraph -Times 1 -Exactly
    }

    It "keeps an existing session with sufficient permissions" {
        Mock Get-MgContext { [PSCustomObject]@{ Account = "admin"; TenantId = "T1"; Scopes = $AllScopes } }
        (Invoke-ScriptCopy -Name "Get-IntuneGroupAssignments.ps1").ExitCode | Should -Be 0
        Should -Invoke Connect-MgGraph -Times 0 -Exactly
        Should -Invoke Disconnect-MgGraph -Times 0 -Exactly
    }
}

Describe "Get-WindowsInstallDate.ps1" {
    BeforeEach {
        Mock Get-CimInstance { [PSCustomObject]@{ InstallDate = [datetime]"2024-05-06" } }
    }

    It "uses the oldest previous installation" {
        Mock Test-Path { $true }
        Mock Get-ItemProperty { [PSCustomObject]@{ InstallDate = 1700000000 }; [PSCustomObject]@{ InstallDate = 1600000000 } }
        $Result = Invoke-ScriptCopy -Name "Get-WindowsInstallDate.ps1"
        $Result.Output | Should -Match "2020-09-13 \(registry"
        $Result.Output | Should -Not -Match "\[WARNING\]"
    }

    It "warns if only the date of the running Windows is known" {
        Mock Test-Path { $false }
        $Result = Invoke-ScriptCopy -Name "Get-WindowsInstallDate.ps1"
        $Result.Output | Should -Match "2024-05-06 \(CIM"
        $Result.Output | Should -Match "\[WARNING\]"
    }
}

Describe "Remove-MacFinderJunk.ps1" {
    BeforeEach {
        # Real files in the test drive, so nothing outside of it can be deleted.
        $Root = Join-Path -Path $TestDrive -ChildPath "Stick"
        Remove-Item -Path $Root -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "$Root\Sub" -ItemType Directory -Force | Out-Null
        Set-Content -Path "$Root\.DS_Store" -Value "x"
        [System.IO.File]::WriteAllBytes("$Root\Sub\._photo.jpg", [byte[]](0x00, 0x05, 0x16, 0x07, 0x00, 0x02))
        Set-Content -Path "$Root\._config" -Value "A legitimate file"
        Set-Content -Path "$Root\._empty" -Value $null
        Set-Content -Path "$Root\photo.jpg" -Value "x"
        Mock Read-Host { "Y" }
    }

    It "removes only .DS_Store and files with AppleDouble header" {
        $Result = Invoke-ScriptCopy -Name "Remove-MacFinderJunk.ps1" -Parameters @{ Path = $Root }
        $Result.ExitCode | Should -Be 0
        $Result.Output | Should -Match "Kept 2 file"
        @(Get-ChildItem -Path $Root -Recurse -Force -File).Name | Sort-Object | Should -Be @("._config", "._empty", "photo.jpg")
    }

    It "removes nothing with -WhatIf or without confirmation" {
        (Invoke-ScriptCopy -Name "Remove-MacFinderJunk.ps1" -Parameters @{ Path = $Root; WhatIf = $true }).ExitCode | Should -Be 0
        Mock Read-Host { "N" }
        (Invoke-ScriptCopy -Name "Remove-MacFinderJunk.ps1" -Parameters @{ Path = $Root }).ExitCode | Should -Be 0
        @(Get-ChildItem -Path $Root -Recurse -Force -File).Count | Should -Be 5
    }

    It "requires a path" {
        $Command = Get-Command -Name (Join-Path -Path $RepoRoot -ChildPath "Remove-MacFinderJunk.ps1")
        $Command.Parameters["Path"].Attributes.Mandatory | Should -Contain $true
    }

    It "continues after a locked file and exits with 1" {
        $Lock = [System.IO.File]::Open("$Root\.DS_Store", "Open", "Read", "Read")
        try {
            (Invoke-ScriptCopy -Name "Remove-MacFinderJunk.ps1" -Parameters @{ Path = $Root }).ExitCode | Should -Be 1
        }
        finally {
            $Lock.Dispose()
        }
        Test-Path -LiteralPath "$Root\Sub\._photo.jpg" | Should -BeFalse
    }
}

Describe "Update-ModulesAndCleanup.ps1" {
    BeforeAll {
        # Shadows the cmdlet, because its mock would only accept real PowerShellGet objects from the pipeline.
        function Uninstall-Module {
            [CmdletBinding(SupportsShouldProcess)]
            param([Parameter(ValueFromPipeline = $true)]$InputObject, [switch]$Force)
            process {
                if ($InputObject.Name -eq $FailingUninstall) { throw "Simulated" }
                if ($PSCmdlet.ShouldProcess($InputObject.Name)) { $Uninstalled.Add("$($InputObject.Name) $($InputObject.Version)") }
            }
        }
        function New-InstalledModule {
            param($Name, $Version, $Dependencies = @())
            [PSCustomObject]@{ Name = $Name; Version = $Version; Dependencies = $Dependencies }
        }
    }

    BeforeEach {
        $Uninstalled = New-Object -TypeName System.Collections.Generic.List[string]
        $FailingUninstall = "none"
        # The latest version of a module comes first.
        $Installed = @((New-InstalledModule "ModA" "2.0"), (New-InstalledModule "ModA" "1.0"), (New-InstalledModule "ModB" "3.0.0"))
        Mock Get-Module { }
        Mock Remove-Module { }
        Mock Update-Module { }
        Mock Read-Host { "Y" }
        Mock Get-InstalledModule { $Installed | Group-Object -Property Name | ForEach-Object { $_.Group[0] } }
        Mock Get-InstalledModule { $Installed | Where-Object { $_.Name -eq $Name } } -ParameterFilter { $AllVersions }
    }

    It "removes older versions" {
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1").ExitCode | Should -Be 0
        $Uninstalled | Should -Be @("ModA 1.0")
    }

    It "removes nothing with -WhatIf or without confirmation" {
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1" -Parameters @{ WhatIf = $true }).ExitCode | Should -Be 0
        Mock Read-Host { "N" }
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1").ExitCode | Should -Be 0
        $Uninstalled.Count | Should -Be 0
    }

    It "keeps older versions if the update failed and exits with 1" {
        Mock Update-Module { throw "Simulated" } -ParameterFilter { $Name -eq "ModA" }
        $Result = Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1"
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "Keeping all versions of ModA"
        $Uninstalled.Count | Should -Be 0
    }

    It "keeps an older version that another module requires" {
        $Installed += New-InstalledModule "ModC" "1.0" @(@{ Name = "ModA"; RequiredVersion = "1.0.0" })
        $Result = Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1"
        $Result.ExitCode | Should -Be 0
        $Result.Output | Should -Match "Keeping ModA 1.0, required by ModC 1.0"
        $Uninstalled.Count | Should -Be 0
    }

    It "keeps versions required by a kept older version" {
        # ModE needs ModD 1.0, and only that old version needs ModA 1.0.
        $Installed += New-InstalledModule "ModD" "2.0"
        $Installed += New-InstalledModule "ModD" "1.0" @(@{ Name = "ModA"; MaximumVersion = "1.5" })
        $Installed += New-InstalledModule "ModE" "1.0" @(@{ Name = "ModD"; RequiredVersion = "1.0" })
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1").ExitCode | Should -Be 0
        $Uninstalled.Count | Should -Be 0
    }

    It "removes an older version if the latest one meets the requirement, or only removed versions need it" {
        $Installed += New-InstalledModule "ModC" "2.0" @(@{ Name = "ModA"; MinimumVersion = "1.0" })
        $Installed += New-InstalledModule "ModC" "1.0" @(@{ Name = "ModA"; RequiredVersion = "1.0" })
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1").ExitCode | Should -Be 0
        $Uninstalled | Should -Be @("ModA 1.0", "ModC 1.0")
    }

    It "uninstalls nothing and exits with 1 if the module list cannot be read" {
        Mock Get-InstalledModule { Write-Error "Simulated" -ErrorAction $ErrorActionPreference }
        $Result = Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1"
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "Failed to read the installed modules"
        Should -Invoke Update-Module -Times 0 -Exactly
        $Uninstalled.Count | Should -Be 0
    }

    It "uninstalls nothing and exits with 1 if the versions of one module cannot be read" {
        Mock Get-InstalledModule { Write-Error "Simulated" -ErrorAction $ErrorActionPreference } -ParameterFilter { $AllVersions -and $Name -eq "ModB" }
        $Result = Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1"
        $Result.ExitCode | Should -Be 1
        $Result.Output | Should -Match "Failed to read the versions of ModB"
        $Uninstalled.Count | Should -Be 0
    }

    It "exits with 1 if an uninstallation fails" {
        $FailingUninstall = "ModA"
        (Invoke-ScriptCopy -Name "Update-ModulesAndCleanup.ps1").ExitCode | Should -Be 1
    }
}
