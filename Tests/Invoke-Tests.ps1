#Requires -Version 5.1

<#
.SYNOPSIS
    Runs all Pester tests of this repository.

.DESCRIPTION
    Used by the git pre-commit hook (.githooks/pre-commit) and the GitHub workflow.
    Exits with the number of failed tests, so any failure blocks the commit or fails the build.

.EXAMPLE
    .\Tests\Invoke-Tests.ps1 -Output Detailed

    Runs all tests and lists every single test result.

.NOTES
    Author:     Christian Kumpfmueller, Claude Opus 5.5 High
    Date:       2026-09-29
    Changelog:  v1.0 - Initial version
#>

[CmdletBinding()]
param(
    [ValidateSet("None", "Normal", "Detailed", "Diagnostic")]
    [string]$Output = "Normal"
)

Import-Module -Name Pester -MinimumVersion 5.0 -ErrorAction Stop

$Config = New-PesterConfiguration
$Config.Run.Path = $PSScriptRoot
$Config.Run.Exit = $true
$Config.Output.Verbosity = $Output
Invoke-Pester -Configuration $Config
