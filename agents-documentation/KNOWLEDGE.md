# Knowledge

Labels: **Verified** (observed or tested, with evidence) ? **Inferred**
(reasoned, not tested) ? **Hypothesis** (to be tested)

General PowerShell and Pester pitfalls are in
`~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md`; this file keeps
only what's specific to this script.

## Environment and commands

- **Unit tests** (Pester 5.5 or later, Windows PowerShell 5.1, a session that
  isn't elevated; the runner refuses elevation and PowerShell 7), from the
  repo root:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`
  From Claude Code's tools, start 5.1 through Bash with
  `env -u PSModulePath powershell.exe ...` (see the pitfalls file, "Running
  Windows PowerShell 5.1 alongside PowerShell 7"). 223 tests, about 80 to
  100 seconds; all passed 2026-12-12 (test-only cycle after 1.1.0, Contesta's
  run) on 5.1.26100 with Pester 6.2.0. **Verified**
- **Old-code check:** `.\Tests\Invoke-UnitTests.ps1 -ScriptPath <copy of
  another version>` runs only the whole-script and exit-code tests against
  that copy. Against v1.0.1 (`git show 11d48c8:ozo-windows-event-log-provider-setup.ps1`,
  saved with CRLF), 59 of 69 fail, as they should; the 10 that pass are
  behaviours v1.0.1 already had right (fresh install, idempotence, x86 DLL,
  exit 1 when the processor probe throws, and so on). **Verified** 2026-12-12
- **Integration tests** (tagged `Integration`; register and remove the real
  provider): only on the lab client VM, elevated, and only when asked:
  `.\Tests\Invoke-IntegrationTests.ps1 -LabComputerName <that machine>`. The
  runner refuses any other machine and the human's workstation. They also
  write a findings file answering D7's two lab questions (does the Event Log
  service keep the DLL mapped; what `wevtutil um` leaves in the registry).
  **Before a run, on the lab client:** move the `OZOLogger` folder out of
  `C:\Program Files\WindowsPowerShell\Modules`; if it's left there, I9 fails,
  because I9 counts only an OZOLogger 1.2.1 that this run installed (or a
  Gallery or NuGet warning from this run). To exercise the NuGet path too,
  also move the all-users NuGet provider aside
  (`C:\Program Files\PackageManagement\ProviderAssemblies\nuget`; and the
  running account's `%LOCALAPPDATA%\PackageManagement\ProviderAssemblies\nuget`
  if present, since `Get-PackageProvider -ListAvailable` may also find that
  one: **Inferred**).
  Last run: 13 of 13 passed on the AD lab client, 2026-12-12 (run 3,
  `reviews/integration-run-3-2026-12-12.md`; run 2 is its own file).
- **Version bump at release:** `Tests/Unit/File.Tests.ps1` asserts the exact
  PSScriptInfo `.VERSION` (now 1.1.0), so the next release changes both the
  script and that test, then reruns the unit suite. **Verified** 2026-12-12.
- **Copying the repo to the lab client:** `.gitattributes` marks `Tests/` as
  `export-ignore`, so `git archive` leaves the tests out; copy the files from
  `git ls-files` instead. **Verified** 2026-12-12 (Pshelly, run 3).
- **Lint:** PSScriptAnalyzer 1.25.0 with `PSScriptAnalyzerSettings.psd1`
  (Error and Warning), leaving out `Tests\Repro`, which is archived review
  evidence against v1.0.1:
  `Get-ChildItem -Path . -Recurse -Include *.ps1, *.psm1, *.psd1 | Where-Object { $_.FullName -notlike '*\Tests\Repro\*' } | Invoke-ScriptAnalyzer -Settings .\PSScriptAnalyzerSettings.psd1`
  0 findings on 5.1 and 7.6.10, and 0 at Information level, 2026-12-12.
  Suppressions: `PSAvoidGlobalVars` and
  `PSUseShouldProcessForStateChangingFunctions` in the test support and the
  two test files that use the fake machine (justified in each file); none in
  the script. **Verified**
- Building the DLLs needs the Windows SDK (`mc.exe`, `rc.exe`), Visual Studio
  build tools (`link.exe`) and, to edit the manifest, `ecmangen.exe` from SDK
  10.0.15063.468. `ozo-messages-compile.cmd` runs the build; outputs are
  gitignored. **Verified**: MANIFEST.md, .gitignore
- **Regenerating the embedded manifest** after changing `ozo-messages.man`
  (D8), from the repo root in a checkout with this repo's `.gitattributes`:
  `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath .\ozo-messages.man).ProviderPath))`
  and paste the result into `$manifestBase64`; then update the SHA256 pin in
  `Tests\Unit\File.Tests.ps1`. **Verified** 2026-12-12 (that's how the
  current value was made).

## Architecture and key facts

- Provider "One Zero One", GUID `{1A87849A-29DF-464E-8AE9-71D981A0667C}`,
  channel `One Zero One/Operational`, event IDs 1000/1001/1002
  (Information/Warning/Error), two string fields (script name, message).
  These are a public contract used by OZOLogger and other OZO scripts; a
  static test checks them in the embedded manifest. **Verified**
- Files go to `<Program Files>\One Zero One\OZO-Windows-Event-Log-Provider\`
  (`ozo-messages.dll`, `ozo-messages.man`). Program Files comes from
  `[Environment]::GetFolderPath('ProgramFiles')` and `wevtutil.exe` from
  `[Environment]::SystemDirectory`, not from environment variables
  (PaulBlart L2). **Verified** by a unit test that plants `windir` and
  `ProgramFiles`.
- **32-bit PowerShell on 64-bit Windows** relaunches itself through
  `%windir%\Sysnative\WindowsPowerShell\v1.0\powershell.exe` (found with
  `GetFolderPath('Windows')`), passing `-Remove`, `-WhatIf`, `-Confirm`,
  `-Verbose`, `-Debug` and `-NonInteractive` when set, and exits with the
  child's code. The child is marked with the process environment variable
  `OZO_WEL_RELAUNCHED=1`, so a child that is still 32-bit exits 1 instead of
  looping. After the relaunch the script is always native, so the path
  functions need no WOW64 branches (D7). **Verified** by a real run from
  SysWOW64's `powershell.exe` with a stubbed copy (ExitCode.Tests W64a-c).
- **Embedded payload:** `$dllx86Base64`, `$dllx64Base64` and
  `$manifestBase64`, all base64 of exact file bytes.
  - x86 DLL SHA256 `54050EB63E2906CFF787AB62358E775175A4EB0212C581F4751B4D8D494DCD2A`,
    x64 DLL SHA256 `175EFEFDF9E4EBDAA3A1461F86E01CE8DD57266DACB00B90F88CB43D27D9F1A9`:
    2,560-byte resource-only images (`.rdata` and `.rsrc` only, nothing
    executable, entry point 0, no imports). Pinned with a PE-shape check in
    `Tests\Unit\File.Tests.ps1` (PaulBlart L3). **Verified**
  - Manifest: the exact bytes of `ozo-messages.man` **as checked out with
    this repo's `eol=crlf`**: 2,441 bytes, ASCII, **CRLF** line endings, no
    byte order mark, no final newline; SHA256
    `449C69E8C9E0D4CB8744FD0C258D7CBE9959191171C8C08A399C464C0436C6B6`. Git
    stores the file with LF, so the base64 matches the working tree, not the
    blob; the unit test compares with the working-tree bytes (D8).
    **Verified**
- **Change detection** is a byte comparison of each installed file with its
  payload (case-sensitive base64, `-cne`). A manifest written by v1.0.1
  (`Out-File`, UTF-16 LE with a BOM) therefore differs, and such machines get
  one update on their first run of the new version. **Verified** (T2b)
- **Decision:** `Get-OZOProviderAction` returns Install, Update, Skip, Remove
  or NothingToRemove from (provider registered, files changed, `-Remove`).
- **Update order (MF8, Linny's lab checks):** write `.new-<id>` files and read
  them back; rename the installed files to `.old-<id>` and the new ones into
  place; read the channel's settings; `wevtutil um` with the `.old` manifest;
  `im` the new one; set up the channel; delete the `.old` files (a refusal is
  a warning; every later run, the already-current one included, clears
  leftovers, skipping files still in use quietly (D13)). If `im` fails, the `.old` files
  are renamed back and registered again. Renaming works while the service
  maps the DLL; overwriting doesn't. **Verified** on the workstation with a
  child process holding the DLL by `LoadLibraryExW(path, 0, 0x22)`
  (Functions.Tests, "mapped by another process").
- **Channel (D7):** enabled, at least 20 MB (`/ms:20971520`), never smaller
  than the size before an update or now; retention is left at the manifest
  default (circular). On the already-current path a disabled channel is
  enabled with a warning, logged only after `sl` succeeds (a disabled channel
  drops events silently; I6, D13), and a smaller one grown.
  `Set-OZOProviderChannel` is the one place for channel settings.
- **`-Remove` and a mapped DLL (D13):** the Event Log service can keep the DLL
  mapped for a few seconds after `um`, so a failed folder delete is retried
  once after `Wait-OZOFileRelease -Seconds 2` (mocked in the tests), then
  warned about, telling the operator to run `-Remove` again later. That later
  `-Remove` finds no provider but the folder, and deletes it with the same
  retry (`Remove-OZOProviderFolder`, shared with `Uninstall-OZOProvider`,
  behind its own `ShouldProcess`), exit 0 (D14).
- **Links and junctions (R2, D15):** `Remove-OZOProviderFolder` deletes
  nothing when the provider folder or `One Zero One` is a reparse point (or
  its attributes can't be read); it warns and returns Warned, exit 0. Tests
  T6e-T6h make real junctions in TestDrive (no elevation needed on 5.1).
  **Verified** 2026-12-12.
- **Hashing:** `Get-OZOFileSha256` (.NET `SHA256`, read-only stream, both
  disposed), never `Get-FileHash`, which returns nothing on 5.1 under
  `powershell.exe -File ... -WhatIf` (I5, D13). A static test forbids
  `Get-FileHash` in the script.
- **OZOLogger (D6):** exactly 1.2.1, for all users, saved with
  `Save-Module -Repository PSGallery -RequiredVersion 1.2.1 -Force` into a
  hidden folder beside the version folders, checked with the verified-upgrade
  procedure's `Test-OZOModuleFile` against the Sectigo thumbprint
  `19427FB7C35C0984D42122170FA173B9242D529D`, each code file's pinned SHA256
  (`-RequiredFileHash`: signature **and** hash; a code file with no pin, or a
  pinned file that is missing, fails) and the manifest's version, moved to a
  hidden staging folder, checked again, then renamed to `1.2.1`. An installed
  `1.2.1` gets the same check (PaulBlart N1, D11).
  Before saving, `Install-OZONuGetProvider` installs the NuGet provider
  (`Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force
  -Scope AllUsers`) when `Get-PackageProvider -ListAvailable` shows none at
  2.8.5.201 or later: PowerShellGet 1.0.0.1's own bootstrap calls
  `ShouldContinue` despite `-Force`, which throws under `-NonInteractive`
  (SF9, lab-verified). A failure there is a warning naming that command,
  result `NuGetUnavailable`, exit 1 (D14; was exit 0 under D13).
  **The NuGet provider bootstrap is protected by HTTPS only (D15):**
  PackageManagement checks no signature on it, and the feed lists no hash
  for it, so nothing in it is signature- or hash-checked; don't write
  otherwise in docs or comments. OZOLogger itself stays signature- and
  hash-pinned. Option B (pin NuGet 2.8.5.208 by SHA256 and Microsoft signer)
  is the recorded hardening for a later release. **Verified** by PaulBlart
  (review 3, R1) against the open-source PackageManagement and the live feed. The event log provider is registered and its channel set up before OZOLogger is looked at, so it works even then. `-Force` on `Save-Module` now
  only accepts the untrusted-repository notice; it has no publisher check to
  bypass. A newer
  version for all users is left alone, unchecked (N8). Never `Install-Module`
  or `Update-Module`. Each run first deletes hidden `.<version>.save-<id>` and
  `.<version>.verify-<id>` folders a killed run left (exact, case-sensitive
  name; folders only; links and junctions skipped) (N7).
- **A new OZOLogger pin updates the version and the hashes together.** The
  version is `ModuleVersion` and the hashes are `ModuleFileHash` (one entry
  per code file: today `OZOLogger.psd1` and `OZOLogger.psm1`), side by side in
  `Get-OZOProviderConfiguration`. Take the hashes from `Save-Module -Name
  OZOLogger -RequiredVersion <new> -Repository PSGallery` into an empty
  folder, and add an entry for any new code file. In the same change, update
  the copies in `Tests\Support\OZOTestSupport.ps1` (`$script:OZOLoggerHash`),
  the expected values in `Functions.Tests.ps1` ("pins the SHA256 ..."), and
  replace the fixture files in `Tests\Fixtures\OZOLogger-1.2.1\` (rename the
  folder too). `LICENSE` and `PSGetModuleInfo.xml` aren't pinned: they're data,
  and PowerShellGet writes `PSGetModuleInfo.xml` afresh on every save.
  1.2.1's hashes: `.psd1` `EB0C138DE76D648D25A1AACAEB1E4521E7EDC2D28D4BFBB5B7C3D5E5941CA057`,
  `.psm1` `3EA724C7CE3CE770C74A2AF18B56BD3F85194AA46B7998A918A0CF1895A72B79`
  (PaulBlart and Pshelly, each with `Save-Module` into an empty folder,
  2026-12-12). **Verified**
- **Exit codes:** 0 success (also: nothing to remove, a leftover folder
  removed or warned about, Gallery unreachable, `-WhatIf`), 1 failure (also: NuGet
  provider couldn't be installed, D14), or the 64-bit child's code after a relaunch. One
  `exit` at the end of the script, behind a `Try`/`Catch`.
- **Testability:** plain functions; every change is behind its own
  `ShouldProcess` in a thin wrapper (`Invoke-OZOWevtutil`,
  `Write-OZOProviderFile`, `Move-OZOItem`, `Remove-OZOItem`, `New-OZOFolder`,
  `Set-OZOProviderChannel`, and the top-level install, remove and module
  functions); no globals; `Set-StrictMode -Version Latest`.

## Test design

- `Tests\Unit\Script.Tests.ps1`: runs a sandbox copy (line 1 removed; the
  test asserts it is exactly `#Requires -RunAsAdministrator`) against a fake
  machine in a global hashtable (`$global:OZOFake`). The script's own
  wrappers are replaced by throwing stubs with the real parameter blocks, then
  mocked; a Pester mock (an alias) wins over a function the script defines
  itself. **Verified** 2026-12-12 on 5.1.
- `Tests\Unit\ExitCode.Tests.ps1`: real `powershell.exe -File` runs of a
  copy with stub functions inserted before `# MAIN`, for the exit codes that
  Pester's `try` hides, and the real 32-bit relaunch.
- `Tests\Unit\Functions.Tests.ps1`: the real functions, loaded by AST, with
  file writes in TestDrive.
- `Tests\Unit\File.Tests.ps1`: static checks: parse on 5.1 and 7, `#Requires`,
  ASCII and CRLF, the manifest and DLL pins, and the structure (every .NET
  write and native call is in its wrapper behind `ShouldProcess`; every
  outside command has a mock and a child-process stub).
- Both whole-script files take `-ScriptPath`, so the same tests run against
  v1.0.1 to show which bugs they catch.
- `Tests\Fixtures\OZOLogger-1.2.1\`: the genuine OZOLogger 1.2.1
  `.psd1` and `.psm1` from the Gallery, which every fake save and install
  writes, so the real hash pin is exercised; a test may add a line to one
  (`TamperedFile`) to make a validly signed file with the wrong bytes.
  `.gitattributes` marks them `-text`, because a line-ending change would
  break their hashes; a test checks them against the pins.
- `Tests\Repro\M2-2026-12-12\`: Pshelly's M2 review harness and repros,
  kept as evidence; they target v1.0.1 and aren't part of the suite.

## Pitfalls and fixes

Found in the M2 review (`reviews/m2-code-review-2026-12-12.md`) and fixed on
2026-12-12; the test that fails on v1.0.1 is named after each.

- `(Compare-Object ...) -eq $true` was never true, so an existing install
  was never updated (MF1). Fixed with a case-sensitive byte comparison.
  Tests: T3, T4, Test-OZOFileCurrent.
- `-Remove` without the provider installed it (MF2). Tests: T6, E6.
- `-WhatIf` changed the machine: `Start-Process` has no `-WhatIf` on 5.1 and
  `WriteAllBytes` ignores it (MF3). Tests: W1-W4, E10, the wrappers' tests.
- `wevtutil` exit codes were ignored (MF4). Tests: T7b, T8, T8b, E5.
- `Get-Module` without `-ListAvailable` meant OZOLogger was never installed
  (MF5, shipped with PaulBlart M1). Tests: M2, M3.
- The script always exited 0 (MF6). Tests: E2, E5, E7, E9, T9.
- `CIM_Processor` returns one object per socket, so two-socket servers failed
  (MF7). Tests: T10, E4.
- An update unregistered the provider before writing files (MF8). Tests:
  T11, T11b, T12, T12b, and the mapped-DLL test.
- `Set-Variable -Name $Global:oesConfiguration` made nothing read-only (SF1);
  global state was left behind and reused (SF2). Tests: G1, G2, the static
  "no global variables" test.
- `-Remove` with the folder missing never unregistered (SF3). Test: T7.
- Version 1.0.1 crashed under `-WhatIf` on a fresh machine before reaching
  `wevtutil`, so "no wevtutil call" alone passes for the wrong reason; W1 and
  E10 also assert that nothing threw.

## Developed expertise

- Pester mocks do reach commands called from class methods (the old
  hypothesis was refuted in the M2 spike); the script no longer has classes.
- A `ParamBlockAst`'s extent doesn't include its attributes, so a stub built
  from it loses `[CmdletBinding()]` and the common parameters. **Verified**
  2026-12-12 (reported for the shared pitfalls file).
