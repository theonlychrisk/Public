# PowerShell Scripts ⚡

[![Test](https://github.com/theonlychrisk/Public/actions/workflows/test.yml/badge.svg)](https://github.com/theonlychrisk/Public/actions/workflows/test.yml)

A collection of PowerShell scripts for Microsoft 365, Intune and Windows administration that I use in my daily work. Shared here as a backup and for anyone who finds them useful.

## Scripts

| Script | Description | Requirements |
|--------|-------------|--------------|
| [Disable-M365SelfService.ps1](Disable-M365SelfService.ps1) | Disables Self-Service Purchase for all Microsoft 365 products and third-party offer types after confirmation. Exports the previous values. Supports `-WhatIf`. Run it regularly, because Microsoft allows new products by default. | Global or Billing Administrator; `MSCommerce` module |
| [Enable-WindowsInsiderBuilds.ps1](Enable-WindowsInsiderBuilds.ps1) | Enables Windows Insider builds and configures the Experimental (formerly Dev), Beta or Release Preview channel. Raises the diagnostic data level, which Insider builds require. Supports `-WhatIf` and `-Undo`. | Local administrator |
| [Get-IntuneGroupAssignments.ps1](Get-IntuneGroupAssignments.ps1) | Lists Intune policies, apps, scripts, update profiles, enrollment configurations and Autopilot profiles assigned directly to an Entra ID group, including exclusions. Assignments to all users, all devices or parent groups are not included. | Intune read permissions; `Microsoft.Graph.Authentication` module |
| [Get-WindowsInstallDate.ps1](Get-WindowsInstallDate.ps1) | Shows the original Windows installation date, even after feature updates, and the method used. | None |
| [Remove-MacFinderJunk.ps1](Remove-MacFinderJunk.ps1) | Finds macOS Finder junk files (`.DS_Store`, `._*`) recursively in a given folder and removes them after confirmation. Supports `-WhatIf`. | Local administrator |
| [Update-ModulesAndCleanup.ps1](Update-ModulesAndCleanup.ps1) | Updates installed PowerShell modules and removes older duplicate versions that no other module requires. Supports `-WhatIf`. | Local administrator for modules in the `AllUsers` scope |

Missing modules are installed automatically for the current user.

## Usage

All scripts target Windows PowerShell 5.1. Every script contains comment-based help with details, examples and a changelog:

```powershell
Get-Help .\Get-IntuneGroupAssignments.ps1 -Full
```

Files downloaded from the internet are blocked by Windows. Review the script, then unblock it:

```powershell
Unblock-File -Path .\Get-WindowsInstallDate.ps1
.\Get-WindowsInstallDate.ps1
```

## Compatibility

- Supported: Windows PowerShell 5.1. The scripts are tested on Windows 11 and Windows Server.
- PowerShell 7 may work, but is not officially supported.

## Contributing

Conventions for all scripts are documented in [AGENTS.md](AGENTS.md). Before committing, enable the pre-commit hook once and run the tests:

```powershell
git config core.hooksPath .githooks
.\Tests\Invoke-Tests.ps1
```

The tests require Pester 5 or later and PSScriptAnalyzer. They run automatically before each commit and on GitHub for every push and pull request.

## License

Licensed under the [MIT License](LICENSE). Code based on the work of others is listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Disclaimer

The scripts in this repository are provided "as is", without warranty of any kind. Test them in a non-production environment first. I assume no responsibility for any damage or issues arising from their use.
