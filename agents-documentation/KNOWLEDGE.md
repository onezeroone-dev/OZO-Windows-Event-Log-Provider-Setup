# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

## Environment and commands

- **No automated test suite exists.** Planned command once it does:
  `Invoke-Pester -Path ./tests -Output Detailed` from the repo root.
  **Verified** (2026-12-04): repo file listing
- Lint: `Invoke-ScriptAnalyzer -Path . -Recurse` (no settings file; default
  rules). Baseline 2026-12-04 (PSScriptAnalyzer 1.25.0, PowerShell 7.6.10):
  27 Warning `PSAvoidGlobalVars` (lines 166-321), 4 Information
  `PSAvoidTrailingWhitespace`. **Verified** (2026-12-04)
- Building the DLLs needs the Windows SDK (`mc.exe`, `rc.exe`), Visual Studio
  build tools (`link.exe`) and, to edit the manifest, `ecmangen.exe` from SDK
  10.0.15063.468. `ozo-messages-compile.cmd` runs the build; outputs are
  gitignored. **Verified**: MANIFEST.md, .gitignore
- Tooling on the human's workstation 2026-12-04: PowerShell 7.6.10 and 5.1,
  PSScriptAnalyzer 1.25.0, Pester 6.2.0, OZOLogger 1.1.0. **Verified**

## Architecture and key facts

- Provider "One Zero One", GUID `{1A87849A-29DF-464E-8AE9-71D981A0667C}`,
  channel `One Zero One/Operational`, event IDs 1000/1001/1002
  (Information/Warning/Error), two string fields (script name, message).
  These are a public contract used by OZOLogger and other OZO scripts.
  **Verified**: embedded manifest and GUIDE.md
- Files are written to `%ProgramFiles%\One Zero One\OZO-Windows-Event-Log-Provider\`
  (`ozo-messages.dll`, `ozo-messages.man`). **Verified**: code lines 67-69, manifest
- The embedded `$manifestXML` matches `ozo-messages.man` apart from
  whitespace. **Verified** (2026-12-04): whitespace-normalised comparison
- The DLLs are embedded as base64 strings (`$dllx86Base64`,
  `$dllx64Base64`); there is no hash or signature check that they match a
  build of the manifest. **Verified**: code lines 271-272
- Architecture selection uses `CIM_Processor.Architecture`: 0 = x86,
  9 = x64; anything else (ARM64 = 12) is rejected. **Verified**: code lines 99-109
- The script defines its own `Write-OZOProvider`, shadowing OZOLogger's
  export of the same name, because OZOLogger may not be installed yet.
  Falls back to `Microsoft-Windows-PowerShell` event 4100. **Verified**: code lines 249-267
- `#Requires -RunAsAdministrator`; no module requirements; no version or
  edition declared. **Verified**: line 1

## Pitfalls and fixes

- `(Compare-Object ...) -eq $true` (lines 121, 144) is never true:
  `Compare-Object` returns difference objects or nothing, never `$true`.
  So whenever the DLL or manifest already exists, the script decides "not
  changed" and an existing install is never updated. **Verified** (2026-12-04)
  that the expression yields a falsy result for differing inputs on PS 7.6.10
  and 5.1; the consequence for the script is **Inferred**
- `-Remove` when the provider does not exist falls through to the
  "does not exist" branch and **installs** it (lines 166-180).
  **Inferred**: code reading
- `SupportsShouldProcess` is declared but never used; `wevtutil` via
  `Start-Process` and `[IO.File]::WriteAllBytes` ignore `-WhatIf`, so
  `-WhatIf` makes real changes. **Inferred**
- `wevtutil` exit codes are never checked (`Start-Process` without
  `-PassThru`), so failed registration is reported as success. **Inferred**
- `Set-Variable -Name $Global:oesConfiguration -Option ReadOnly` (line 318)
  passes the object as the variable name, so the configuration is not made
  read-only. **Inferred**
- `Get-Module -Name OZOLogger` without `-ListAvailable` (line 222) only sees
  imported modules, so on a fresh machine OZOLogger is reported "not
  available" and never installed. **Inferred**
- `RemoveProvider` writes the payload manifest into the Program Files folder
  when it's missing, without creating the folder first (line 196).
  **Inferred**
- On a multi-socket machine `CIM_Processor` returns several objects, and
  assigning the array to the `[Int16]` property may throw. **Hypothesis**
- The fallback `New-WinEvent` call (line 265) passes the payload
  positionally after `-Id`. **Hypothesis**: check parameter positions
- **Unpinned module install:** `InstallModules` (around lines 219-245) runs
  an unpinned `Update-Module`/`Install-Module` for OZOLogger when OZOLogger
  is loaded in the session. OZO-Lab's build therefore runs this script in a
  child `powershell.exe` without importing OZOLogger first. **Inferred**
  (Linny, reading, 2026-12-05; moved here from OZO-Lab's KNOWLEDGE.md).

## Developed expertise

- Script-level code runs on load and `#Requires -RunAsAdministrator` also
  applies to dot-sourcing, so tests need a structural change or AST
  loading. Pester mocks may not reach commands called from inside
  PowerShell class methods. **Hypothesis**: prove with a small spike before
  committing to a test design
