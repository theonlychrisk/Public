# AGENTS.md

Guidelines for AI agents and contributors working on the PowerShell scripts in this repository.

## Principles

- Simple beats clever. Prefer readable, linear code over compact one-liners, even if it takes more lines.
- Abstract only where it clearly pays off (a helper used several times, or one that hides real complexity like Graph paging).
- Scripts are standalone: no shared modules, no dot-sourcing between scripts.
- Target Windows PowerShell 5.1. No PowerShell 7-only syntax (`??`, `?:`, `&&`, `||`, `-Parallel`).
- ASCII only in `.ps1` files. Files are saved as UTF-8 without BOM, which PowerShell 5.1 reads as ANSI.

## File Layout

```powershell
#Requires -Version 5.1

<#
.SYNOPSIS
    ...
#>
[CmdletBinding()]
param()

#region ==== Functions =============================================================================
function Get-Something {
    ...
}
#endregion =========================================================================================

#region ==== Module Installation ===================================================================
...
#endregion =========================================================================================

#region ==== Main ==================================================================================
...
#endregion =========================================================================================
```

- `#Requires -Version 5.1` comes first, followed by further `#Requires` lines if needed (e.g. `-RunAsAdministrator`) and one blank line.
- `[CmdletBinding()]` and `param()` are always present, also in scripts without parameters.
- The blank line after `#Requires` and the `param()` block are required for `Get-Help .\Script.ps1`: without them, PowerShell does not find the help or assigns it to the first function.
- Group code in regions: one for functions, then one per logical step of the main logic. Regions are not nested.
- Region lines are banners exactly 100 characters wide: `#region ==== Title Case ` and `#endregion `, each padded with `=` to column 100 (see above).
- File and function names use approved `Verb-Noun` names (`Get-Verb`).

## Comment-Based Help

```powershell
<#
.SYNOPSIS
    One sentence describing what the script does.

.DESCRIPTION
    Optional. Only when the synopsis is not enough (behavior, prerequisites, caveats).

.EXAMPLE
    Optional. Required when the script has parameters or switches.

.NOTES
    Author:     Christian Kumpfmueller, <AI model if used>
    Date:       YYYY-MM-DD
    Credits:    Optional, URL of the original source
    Reference:  Optional, message center ID / docs URL
    Changelog:  v1.0 - Initial version
                v1.1 - Short description of the change
#>
```

- Values in `.NOTES` are aligned at the same column.
- `Date` is the date of the last change. Add a changelog line for every functional change.

## Naming and Syntax

- PascalCase for all variables and parameters (`$GroupName`, `$AllModules`).
- Never assign to automatic variables (`$Profile`, `$Input`, `$Args`, `$Matches`, `$Error`, `$_`, ...).
- No aliases (`Where-Object`, not `?` / `where`). Use full parameter names.
- Double quotes by default. Single quotes only where the string must contain a literal `$` (e.g. Graph `$expand`, `$select`).
- `-not` instead of `!`. Use `-notcontains` / `-notin` instead of `-not $x -contains $y` (precedence bug).
- Wrap results in `@(...)` when used as a collection (`.Count`, indexing), so a single result or `$null` behaves correctly.
- Opening brace on the same line; `else` / `catch` start on a new line after the closing brace.

## Console Output

Use `Write-Host` with a tag and a fixed color:

| Tag         | Color  | Use                                 |
|-------------|--------|-------------------------------------|
| `[INFO]`    | Cyan   | Progress and status messages        |
| `[SUCCESS]` | Green  | An action or the script completed   |
| `[WARNING]` | Yellow | Non-fatal problem, script continues |
| `[ERROR]`   | Red    | Failure                             |

- Untagged output is only for results and menus: headings in Cyan, list items in the default color, empty results as `  (none)` in DarkGray.
- Objects written to the pipeline between `Write-Host` calls are piped to `Out-Host`, so the output stays in order.

## Error Handling

- Wrap actions that can fail in `try` / `catch` and add `-ErrorAction Stop`, otherwise non-terminating errors skip the `catch` block.
- Error messages: `Write-Host "[ERROR] <what failed>: $_" -ForegroundColor Red`.
- Fatal errors end the script with `exit 1`. Do not mix `exit` and `return` at script level.
- Use `-ErrorAction SilentlyContinue` only where a failure is expected and harmless.

## Modules

Install missing modules for the current user, then import them. Updating modules is the job of `Update-ModulesAndCleanup.ps1`.

```powershell
#region ==== Module Installation ===================================================================
$RequiredModules = @(
    "Module.One",
    "Module.Two"
)

foreach ($Module in $RequiredModules) {
    if (-not (Get-Module -ListAvailable -Name $Module)) {
        Write-Host "[INFO] Installing module: $Module" -ForegroundColor Cyan
        Install-Module -Name $Module -Scope CurrentUser -Force -AllowClobber
    }
    Import-Module -Name $Module -Force
}
#endregion =========================================================================================
```

## Microsoft Graph

- Require only the modules actually used (`Invoke-MgGraphRequest` lives in `Microsoft.Graph.Authentication`).
- Request the least-privileged read scopes needed.
- Collections are paged: always follow `@odata.nextLink`.
- Escape user input in OData filters (`'` becomes `''`).
- `Invoke-MgGraphRequest` returns hashtables: their `.Count` is the number of keys, not items.
- Disconnect at the end of the script.

## User Interaction

- Prompts and messages are in English.
- Yes/No prompts use `(Y/N)` and compare with `-eq "Y"` (case-insensitive).
- Scripts that change the system support `-WhatIf` where practical (`[CmdletBinding(SupportsShouldProcess)]`).

## Comments

- Comment the *why*, not the *what*: intent, non-obvious values, API quirks, workarounds.
- Do not restate the next line or repeat what a `Write-Host` message already says.
- English, full sentences, capitalized, ending with a period. Keep them short, one line if possible.
- Magic values get a comment explaining their meaning (`# Value 2 = enable preview builds.`).
- No commented-out code, no closing-brace comments, no change notes in code (use the changelog).

## Testing

- Run `.\Tests\Invoke-Tests.ps1` before committing. The same tests run on GitHub Actions for every push and pull request (`.github/workflows/test.yml`).
- The pre-commit hook (`.githooks/pre-commit`) runs the tests and blocks failing commits. Enable it once per clone with `git config core.hooksPath .githooks`; skip it only in exceptional cases with `git commit --no-verify`.
- `Tests/Scripts.Tests.ps1` checks every script in the repository root: parse errors, PSScriptAnalyzer, ASCII only, `#Requires -Version 5.1`, `param()` block, `Get-Help` synopsis and `.NOTES` fields.
- Analyzer rules live in `PSScriptAnalyzerSettings.psd1`. Fix findings instead of excluding rules; exclude a rule only if it contradicts this file.
- Requires Pester 5+ and PSScriptAnalyzer: `Install-Module -Name Pester, PSScriptAnalyzer -Scope CurrentUser -Force -SkipPublisherCheck`.
- New checks that can be automated belong in `Tests/Scripts.Tests.ps1`.

## Review Checklist

- [ ] Tests pass.
- [ ] Every `catch` block is reachable (`-ErrorAction Stop`).
- [ ] `.Count` is only used on arrays (`@(...)`).
- [ ] No overwritten automatic variables, no aliases, ASCII only.
- [ ] Layout, regions, help block, output tags and comments follow this file.
