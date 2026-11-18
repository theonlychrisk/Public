# Pester shares variables between BeforeAll and It blocks, which PSScriptAnalyzer cannot see.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseDeclaredVarsMoreThanAssignments", "")]
param()

BeforeDiscovery {
    $RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $Scripts = @(Get-ChildItem -Path $RepoRoot -Filter "*.ps1" -File | ForEach-Object {
        @{ Name = $_.Name; Path = $_.FullName }
    })
}

BeforeAll {
    $SettingsPath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "PSScriptAnalyzerSettings.psd1"
}

Describe "<Name>" -ForEach $Scripts {
    BeforeAll {
        $Content = Get-Content -Path $Path -Raw
        $ParseErrors = $null
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$ParseErrors)
        $HelpContent = $Ast.GetHelpContent()
    }

    It "has no parse errors" {
        $ParseErrors | Should -BeNullOrEmpty
    }

    It "has no PSScriptAnalyzer findings" {
        $Findings = Invoke-ScriptAnalyzer -Path $Path -Settings $SettingsPath |
            ForEach-Object { "Line $($_.Line): $($_.RuleName) - $($_.Message)" }
        $Findings | Should -BeNullOrEmpty
    }

    It "contains only ASCII characters" {
        $Content | Should -Not -Match "[^\x00-\x7F]"
    }

    It "starts with #Requires -Version 5.1" {
        ($Content -split "\r?\n")[0] | Should -BeExactly "#Requires -Version 5.1"
    }

    It "has a param() block" {
        $Ast.ParamBlock | Should -Not -BeNullOrEmpty
    }

    It "has a synopsis that Get-Help can read" {
        # Without help, Get-Help returns the syntax line, which contains the file name.
        $Synopsis = (Get-Help -Name $Path).Synopsis
        $Synopsis | Should -Not -BeNullOrEmpty
        $Synopsis | Should -Not -BeLike "*$Name*"
    }

    It "uses 100-character region banners" {
        $RegionLines = @(($Content -split "\r?\n") | Where-Object { $_ -match "^\s*#(end)?region" })
        foreach ($Line in $RegionLines) {
            $Line | Should -Match "^#region ==== \S.* =+$|^#endregion =+$"
            $Line.Length | Should -Be 100 -Because "'$Line' must be exactly 100 characters wide"
        }
    }

    It "has Author, Date and Changelog in .NOTES" {
        $HelpContent.Notes | Should -Match "Author:\s+\S"
        $HelpContent.Notes | Should -Match "Date:\s+\d{4}-\d{2}-\d{2}"
        $HelpContent.Notes | Should -Match "Changelog:\s+v\d+\.\d+ - "
    }
}
