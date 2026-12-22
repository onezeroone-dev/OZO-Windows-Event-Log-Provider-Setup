# OZO Windows Event Log Provider Setup: onboarding plan (variant 1)

Status: **Done** 2026-12-12. M1 to M5 finished; v1.1.0 released.

Written by Pshelly on 2026-12-04; approved by the human
on 2026-12-12 with the amendments marked "(2026-12-12)" below.

## Scope

`ozo-windows-event-log-provider-setup.ps1` (324 lines, v1.0.1, published to
the PowerShell Gallery), `ozo-messages.man`, `ozo-messages-compile.cmd`, and
README/GUIDE/MANIFEST/CHANGELOG. The provider name, GUID, channel and event
IDs are a contract with OZOLogger and every OZO script that logs, so they
must not change. The script name and `-Remove` must keep working.

## (a) Read and understand

Done on 2026-12-04 at onboarding depth; see [../KNOWLEDGE.md](../KNOWLEDGE.md).
Settled by the human on 2026-12-12:
1. ARM64: not supported (DECISIONS D2).
2. Installing OZOLogger from the Gallery at run time: kept (D3).
3. PowerShell targets: Windows PowerShell 5.1 only (D4). The script gains
   `#Requires -Version 5.1` and must still parse in `pwsh`.

## (b) Initial code review (Pshelly)

**Tooling:** `Invoke-ScriptAnalyzer -Path . -Recurse`; baseline 27 Warning
`PSAvoidGlobalVars` and 4 Information. Propose a `PSScriptAnalyzerSettings.psd1`.
Parse check on both `pwsh` and `powershell.exe`.

**What I'll check:** install / update / remove decision logic as a truth
table; error handling around `wevtutil` (exit codes), file writes and module
install; `-WhatIf` via real `ShouldProcess` calls with `ConfirmImpact`
Medium; global state (`$Global:oesConfiguration`) versus passing the
configuration object in; `Set-StrictMode`; the processor-architecture probe
(multi-socket, ARM64); idempotence (running twice changes nothing the second
time); the fallback logger.

**Preliminary observations** (from reading; to be confirmed with mocked
repros in M2):

| Severity | Location | Observation |
|---|---|---|
| Must fix | `ozo-windows-event-log-provider-setup.ps1:121`, `:144` | `(Compare-Object ...) -eq $true` is always falsy (verified), so an existing install is never updated. |
| Must fix | `:166-180` | `-Remove` with no provider installed installs it. |
| Must fix | `:32`, `:199-215` | `-WhatIf` is advertised but `wevtutil` and file writes run anyway. |
| Must fix | `:199`, `:211`, `:215` | `wevtutil` exit codes ignored; failures reported as success. |
| Must fix | `:222` | `Get-Module` without `-ListAvailable`: OZOLogger is never installed on a fresh machine. |
| Should fix | `:318` | `Set-Variable -Name <object>` doesn't make the config read-only. |
| Should fix | `:196` | Writes the manifest into a folder that may not exist. |
| Should fix | `:62` | Multi-socket `CIM_Processor` array into `[Int16]` (Hypothesis). |
| Should fix | `:265` | Positional payload in the fallback `New-WinEvent` (Hypothesis). |
| Consider | `:271-272` | Embedded DLLs with no hash or signature check (see PaulBlart). |

**Output:** a review grouped **must fix / should fix / consider** with
`path:line`, what, why and the fix as code. No code changes until the human
picks which findings to act on. Every bug fix gets a test that fails on the
old code first.

## (c) Comments and documentation pass (with Commela)

After M2. Commela checks the OZO house comment style, the help block
(`.SYNOPSIS` currently just says "See description"; no `.EXAMPLE`), README,
GUIDE and MANIFEST accuracy (MANIFEST.md uses placeholder `example.*` names
where the real build uses `ozo-messages.*`; the CHANGELOG title says
"Window" for "Windows"), the GUIDE screenshot's alt text, and adds README
credits. Documentation-only changes need a parse check, not a test run.

## (d) Automated tests (CRITICAL: none exist)

**Testability first:** the script runs on load, uses classes and a global,
and requires elevation, so it can't be dot-sourced in a normal test session.
Before writing tests, run a short spike to confirm whether Pester mocks reach
commands called from class methods (Hypothesis that they may not). Then
either:
1. Refactor the decision logic into plain functions that take the
   configuration as a parameter, with the main body run only on invocation.
   Keeps the single-file Gallery shape and the same CLI. Preferred.
2. Keep classes but inject the external calls (wevtutil runner, file
   writer, module installer) as script blocks the tests can replace.

**Unit tests (run anywhere, unelevated):** mock `Get-WinEvent`,
`Get-CimInstance`, `Test-Path`, file reads/writes, `Start-Process` (or the
wevtutil wrapper), `Get-Module`, `Update-Module`, `Install-Module` and
`New-WinEvent`. Cases: the full install/update/skip/remove truth table,
including `-Remove` with no provider; DLL and manifest unchanged vs changed;
x86, x64, ARM64 and multi-socket probes; `wevtutil` non-zero exit; module
present, absent and failing to install; `-WhatIf` performs no writes; the
embedded manifest still equals `ozo-messages.man` (a cheap guard against
drift); the embedded DLL base64 decodes to a valid PE image.

**Integration tests (tagged `Integration`, only when asked):** real install,
re-run (idempotent), update, write an event with `New-WinEvent` and read it
back, then `-Remove`, all on the lab **client VM**
(`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`, which has the current
evaluation dates). Registering a provider is machine-wide
state, so not on the human's workstation. Not started for this task.

**Command:** `Invoke-Pester -Path ./tests -Output Detailed`; add it to the
README and KNOWLEDGE.md. Contesta audits once the suite is meant to be
complete.

## Teammates

- **PaulBlart (matters here):** the script runs elevated, writes binary DLLs
  decoded from base64 into Program Files and registers them system-wide,
  with no check that they match a build of the reviewed manifest; it also
  runs `Install-Module` from the Gallery as administrator without pinning a
  version or repository. He should look at provenance (reproducible build,
  hash pinning, Authenticode signing of the script and DLLs) and the
  runtime install.
- **Linny:** event channel administration (enabled-by-default, retention
  and size of the Operational log), and whether removal leaves registry
  residue under the WINEVT publishers key.

## (e) Release (2026-12-12)

The same cycle as the AD scripts, after M2 to M4:

1. Lawra: licence, copyright line and credits check.
2. Add `SECURITY.md` (the repo is public and on the Gallery, and has none).
3. Contesta audits the suite; her run is the one reported.
4. `merge-release` (squash-merge `development` into `main`, tagged release).
5. The human publishes with OZO-Publish-PowerShell 2.0.0, and the consultant
   verifies the release
   (`~/Git/Orchestrator/claude/knowledge/powershell-gallery-publishing.md`).

## Done when

M2 to M4 are marked done in PLAN.md with evidence, PSScriptAnalyzer is clean
at Warning and above (or each remaining warning justified), and Contesta's
run is recorded; then M5 (release) as in section (e).
