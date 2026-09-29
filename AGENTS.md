# AGENTS.md

Guidelines for AI agents and contributors working on the PowerShell scripts in this repository.

## Principles

- Simple beats clever. Prefer readable, linear code over compact one-liners, even if it takes more lines.
- Abstract only where it clearly pays off (e.g. a helper used several times, or one that hides real complexity like Graph paging).
- Scripts are standalone: no shared modules, no dot-sourcing between scripts.
- Target Windows PowerShell 5.1; do not use PowerShell 7-only syntax (`??`, `?:`, `&&`, `||`, `-Parallel`).
- Use ASCII only in `.ps1` files. Files are saved as UTF-8 without BOM, which PowerShell 5.1 reads as ANSI.

## File Layout

1. `#Requires -Version 5.1`, then further `#Requires` lines if needed (e.g. `-RunAsAdministrator`), then one blank line.
2. Comment-based help.
3. `[CmdletBinding()]` and `param()`, also in scripts without parameters.
4. Functions.
5. Main logic, split into `# --- Section ---` blocks.

The blank line after `#Requires` and the `param()` block are required for `Get-Help .\Script.ps1`: without them, PowerShell does not find the help or assigns it to the first function.

File names and functions use approved `Verb-Noun` names (`Get-Verb`).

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
- No aliases (`Where-Object`, not `?` / `where`; `ForEach-Object`, not `%`). Use full parameter names.
- Double quotes by default. Single quotes only where the string must contain a literal `$` (e.g. Graph `$expand`, `$select`).
- `-not` instead of `!`. Use `-notcontains` / `-notin` instead of `-not $x -contains $y` (precedence bug).
- Use `@(...)` when a result is used as a collection (`.Count`, indexing), so a single result or `$null` behaves correctly.
- Opening brace on the same line; `else` / `catch` start on a new line after the closing brace.

## Console Output

Use `Write-Host` with a tag and a fixed color:

| Tag         | Color  | Use                                   |
|-------------|--------|---------------------------------------|
| `[INFO]`    | Cyan   | Progress and status messages          |
| `[SUCCESS]` | Green  | An action or the script completed     |
| `[WARNING]` | Yellow | Non-fatal problem, script continues   |
| `[ERROR]`   | Red    | Failure                               |

Untagged output is only used for results and menus: headings in Cyan, list items in the default color, empty results as `  (none)` in DarkGray.

When objects are written to the pipeline between `Write-Host` calls, pipe them to `Out-Host` so the output stays in order.

## Error Handling

- Wrap actions that can fail in `try` / `catch` and add `-ErrorAction Stop` to the cmdlet, otherwise non-terminating errors skip the `catch` block.
- Error messages: `Write-Host "[ERROR] <what failed>: $_" -ForegroundColor Red`.
- Fatal errors end the script with `exit 1`. Do not mix `exit` and `return` at script level.
- Use `-ErrorAction SilentlyContinue` only where a failure is expected and harmless.

## Modules

Install missing modules for the current user, then import them. Updating modules is the job of `Update-ModulesAndCleanup.ps1`.

```powershell
# --- Module Installation ---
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
```

## Microsoft Graph

- Require only the modules actually used (`Invoke-MgGraphRequest` lives in `Microsoft.Graph.Authentication`).
- Request the least-privileged read scopes needed.
- Collections are paged: always follow `@odata.nextLink`.
- Escape user input used in OData filters (`'` becomes `''`).
- Disconnect at the end of the script.

## User Interaction

- Prompts and messages are in English.
- Yes/No prompts use `(Y/N)` and compare with `-eq "Y"` (case-insensitive).
- Scripts that change the system support `-WhatIf` where practical (`[CmdletBinding(SupportsShouldProcess)]`).

## Comments

- Comment the *why*, not the *what*: intent, non-obvious values, API quirks, workarounds.
- Do not restate the next line (`# Restart the service` above `Restart-Service`) and do not repeat what a `Write-Host` message already says.
- Section headers: `# --- Title Case ---`, no trailing period.
- Regular comments: English, full sentences, capitalized, ending with a period. Keep them short, one line if possible.
- Magic values get a comment explaining their meaning (`# Value 2 = enable preview builds.`).
- No commented-out code, no closing-brace comments, no change notes in code (use the changelog).

## Testing

- Run `.\Tests\Invoke-Tests.ps1` before committing. The same tests run on GitHub Actions for every push and pull request (`.github/workflows/test.yml`).
- A pre-commit hook (`.githooks/pre-commit`) runs the tests automatically and blocks the commit if one fails. Enable it once per clone: `git config core.hooksPath .githooks`. Skip it in exceptional cases with `git commit --no-verify`.
- `Tests/Scripts.Tests.ps1` checks every script in the repository root: parse errors, PSScriptAnalyzer, ASCII only, `#Requires -Version 5.1`, `param()` block, `Get-Help` synopsis and `.NOTES` fields.
- Analyzer rules are configured in `PSScriptAnalyzerSettings.psd1`. Fix findings instead of excluding rules; exclude a rule only if it contradicts this file.
- Requires Pester 5 or later and PSScriptAnalyzer: `Install-Module -Name Pester, PSScriptAnalyzer -Scope CurrentUser -Force -SkipPublisherCheck`.

## Review Checklist

- `.\Tests\Invoke-Tests.ps1` passes.
- Every `catch` block can actually be reached (`-ErrorAction Stop`).
- `.Count` is only used on arrays (`@(...)`); `Invoke-MgGraphRequest` returns hashtables, whose `.Count` is the number of keys.
- No automatic variables overwritten, no aliases, ASCII only.
- Help block, output tags/colors and comments follow this file.
- New checks that can be automated belong in `Tests/Scripts.Tests.ps1`.
