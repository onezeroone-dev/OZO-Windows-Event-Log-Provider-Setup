# M2 code review: ozo-windows-event-log-provider-setup.ps1 (2026-12-12)

Reviewer: Pshelly. Scope: plan section (b) of
[../plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md](../plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md),
against version 1.0.1 on `development`. Line numbers are those of
`ozo-windows-event-log-provider-setup.ps1` (324 lines). No code was changed.

Decisions taken into account: D2 (no ARM64; the rejection must be a clear
failure with exit 1), D3 (the script keeps installing OZOLogger at run time),
D4 (Windows PowerShell 5.1 only; must still parse in `pwsh`). The fixed
contract (provider name, GUID, channel, event IDs 1000 to 1002, script name,
`-Remove`) is untouched by every fix proposed here. The embedded-DLL
provenance and the safety of the run-time `Install-Module` are PaulBlart's
(`security-review-2026-12-12.md`); only functional bugs in that code are
covered below.

## Summary

| Severity | Count |
|---|---|
| Must fix | 8 |
| Should fix | 9 |
| Consider | 9 |

Preliminary observations from the plan: 8 of 10 **confirmed** by repro, one
**refuted** (the fallback `New-WinEvent` binds correctly), one left to
PaulBlart (embedded DLLs). One was promoted: the multi-socket crash (was a
should-fix hypothesis; it makes the script unusable on two-socket servers).
The missing-folder write in `RemoveProvider` is confirmed and stays a
should-fix (SF3), but its effect is worse than the plan said: `-Remove`
never unregisters. The plan's testability hypothesis (Pester mocks may not
reach class methods) is **refuted**; see "Testability".

## How the findings were checked

All repro code is outside the repo, in
`C:\Users\aliev\AppData\Local\Temp\ozo-wel-m2-review\`. Nothing ran elevated,
and the real provider files on the workstation were checked unchanged
afterwards (`ozo-messages.dll` and `.man`, last written 2026-09-15).

- **`harness\truth-table.Tests.ps1`** (Pester 6.2.0, Windows PowerShell
  5.1.26100): runs a sandbox copy of the real script, with only line 1
  (`#Requires -RunAsAdministrator`) removed, against a stateful fake machine.
  Mocks: `Get-CimInstance`, `Get-WinEvent`, `New-WinEvent`, `Start-Process`
  (fake `wevtutil` that registers on `im` and unregisters on `um`),
  `Get-Module`, `Update-Module`, `Install-Module`. `$env:ProgramFiles` is
  redirected to `TestDrive:` in-process, so the script's own file writes land
  there. Each test asserts the **correct** behaviour, so a failing test is a
  confirmed bug. Result: 6 passed, 13 failed; the same with
  `Set-StrictMode -Version Latest` inserted (`$env:OZO_STRICT=1`), with no new
  errors. Test IDs (T1, W2, M1 ...) are cited below.
- **`child\`**: real `powershell.exe -File` runs of a copy with stub
  functions inserted after the `param` block, to see exit codes and
  behaviour without Pester's `try` around the script.
- **`r1-compare-object.ps1`**, **`r-small.ps1`**, **`facts.ps1`**: small
  single-point repros on 5.1 and 7.6.10.
- **`spike\`**: the testability spike.

### Truth table (no `-WhatIf`)

| `-Remove` | Provider registered | Files on disk vs payload | Should do | Does today | Test |
|---|---|---|---|---|---|
| no | no | any | install (`im`, `sl`), install/update OZOLogger | install; OZOLogger never touched in a fresh process | T1, M1, M2 |
| no | yes | identical | nothing (idempotent) | nothing | T2 |
| no | yes | DLL differs | update (`um`, `im`, `sl`) | nothing ("not changed") | T3 |
| no | yes | manifest differs | update | nothing | T4 |
| no | yes | a file missing | update | update, but `um` comes before the writes (MF8) | T11 |
| yes | yes | any | unregister (`um`) | `um`; files and folder left behind | T5 |
| yes | yes | folder missing | unregister | throws before `um`; provider stays; exit 0 | T7 |
| yes | no | any | nothing | **installs** (`im`, `sl`) | T6 |

Second run after an install changes nothing (T2 passes), but only because
the change detection is broken (MF1); once MF1 is fixed, idempotence depends
on comparing the manifest correctly (see the fix there).

## Must fix

### MF1. An existing install is never updated (`:121`, `:144`). Confirmed.

**What:** `If ((Compare-Object ...) -eq $true)` is never true.
`Compare-Object` returns difference objects or nothing, never `$true`; a
`PSCustomObject -eq $true` is false, an array `-eq $true` filters to an empty
array, and `$null -eq $true` is false. So whenever the DLL or manifest
exists, `InspectDLL`/`InspectManifest` return "not changed", the provider is
skipped, and a new script version with a rebuilt DLL never reaches machines
that have an older one.

**Evidence:** `r1-compare-object.ps1` (5.1 and 7: `False` for differing and
identical input); T3 and T4 (provider registered, DLL or manifest changed:
no `wevtutil` call, old DLL left on disk).

**Two traps a naive fix falls into** (both confirmed in `r1`):
- `Compare-Object` is **case-insensitive** by default; `'QUJD'` and `'qujd'`
  compare equal. Base64 is case-sensitive, so a DLL change could be missed.
- The manifest is compared as one here-string against `Get-Content`'s
  **array of lines**, which always differs (4 differences for an identical
  file). A fix such as `[Boolean](Compare-Object ...)` would update on every
  run, breaking idempotence.

**Fix:**

```powershell
# DLL inspection method
Hidden [Boolean] InspectDLL() {
    # Determine if the DLL exists
    If ((Test-Path -LiteralPath $this.dllPath -PathType Leaf) -eq $false) {
        # DLL does not exist
        Write-OZOProvider -Message "DLL does not exist." -Level "Information"
        return $true
    }
    # Determine if the DLL on disk differs from the payload (case-sensitive: base64 is)
    [String] $onDisk = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($this.dllPath))
    return ($onDisk -cne $this.dllBase64)
}
# Manifest inspection method
Hidden [Boolean] InspectManifest() {
    # Determine if the manifest exists
    If ((Test-Path -LiteralPath $this.manifestPath -PathType Leaf) -eq $false) {
        # Manifest does not exist
        Write-OZOProvider -Message "Manifest does not exist." -Level "Information"
        return $true
    }
    # Compare as whole text; normalise line endings and trailing whitespace (Out-File adds a final newline)
    [String] $onDisk  = (Get-Content -LiteralPath $this.manifestPath -Raw) -replace "`r`n", "`n"
    [String] $payload = $this.manifestXML -replace "`r`n", "`n"
    return ($onDisk.TrimEnd() -cne $payload.TrimEnd())
}
```

Keep the existing "differences" / "has not changed" log lines around these.
`Get-Content -Raw` then `-ceq` round-trips what the script writes with
`Out-File` on both editions (`r1`: True; 5.1 writes UTF-16 LE with a BOM).
Tests: T3, T4 and T2 (idempotence) must all pass.

### MF2. `-Remove` on a machine without the provider installs it (`:166-180`). Confirmed.

**What:** the first branch needs `providerExists` **and** `$Remove`; when the
provider is absent, control falls to the third branch (`providerExists -eq
$false`), which ignores `$Remove` and installs.

**Evidence:** T6: `-Remove` on a clean machine ran `wevtutil im` and `sl`.

**Fix:** make the decision one small function that's easy to test
exhaustively, and act on its answer:

```powershell
Function Get-OZOProviderAction {
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][Boolean] $ProviderExists,
        [Parameter(Mandatory = $true)][Boolean] $FilesChanged,
        [Parameter(Mandatory = $true)][Boolean] $Remove
    )
    # Determine if the operator requested removal
    If ($Remove -eq $true) {
        # Determine if there is a provider to remove
        If ($ProviderExists -eq $true) { return "Remove" } Else { return "NothingToRemove" }
    }
    # Determine if the provider is missing
    If ($ProviderExists -eq $false) { return "Install" }
    # Determine if the DLL or manifest has changed
    If ($FilesChanged -eq $true) { return "Update" } Else { return "Skip" }
}
```

`NothingToRemove` logs "Provider is not installed; nothing to remove." and
exits 0 (removal is idempotent). This also retires the unreachable `Else` at
`:183-186` and the misleading `(dllChanged -And manifestChanged) -eq $false`
at `:181` (see C5).

### MF3. `-WhatIf` makes real changes (`:32`, `:205-215`). Confirmed.

**What:** `SupportsShouldProcess` is declared but `ShouldProcess` is never
called. A script's `-WhatIf` reaches compiled cmdlets even from class
methods, so `New-Item` and `Out-File` are skipped, but:
- `[System.IO.File]::WriteAllBytes` (`:207`) is .NET and ignores it;
- **`Start-Process` has no `-WhatIf` in Windows PowerShell 5.1** (it does in
  7), so on the supported edition `wevtutil im`, `um` and `sl` all run.

**Evidence:** `facts.ps1` (`Start-Process` supports WhatIf: False on 5.1,
True on 7). W2 (files left by an earlier `-Remove`, provider unregistered,
`-WhatIf`): the DLL on disk was overwritten and `wevtutil im` and `sl` were
called. W1 (fresh machine, `-WhatIf`): `New-Item` was skipped, so
`WriteAllBytes` threw "Could not find a part of the path"; `-WhatIf` crashes
instead of reporting. (W1 passes on the old code only because of that crash;
the real test must also assert that no exception escaped.) A real `-File` run with `-WhatIf` (`child\`) attempted
`WriteAllBytes` on the real `C:\Program Files\...\ozo-messages.dll` and was
stopped only because the session wasn't elevated.

**Fix:** put each change behind a function with its own `ShouldProcess`
(this is also the seam the tests need; see "Testability"):

```powershell
Function Invoke-OZOWevtutil {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $ArgumentList,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Target
    )
    # Determine if the operator wants this change (false under -WhatIf)
    If ($PSCmdlet.ShouldProcess($Target, ("wevtutil " + ($ArgumentList -join " ")))) {
        # Run wevtutil and report its output verbosely
        & $Path @ArgumentList 2>&1 | ForEach-Object { Write-Verbose -Message ([String]$_) }
        return ($LASTEXITCODE -eq 0)
    }
    return $true
}

Function Write-OZOProviderFile {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Path,
        [Parameter(Mandatory = $true)][Byte[]] $Bytes
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Path, "Write file")) {
        [System.IO.File]::WriteAllBytes($Path, $Bytes)
    }
}
```

With `ConfirmImpact = "Medium"` and the default `$ConfirmPreference`
(High), nothing prompts, so the script stays non-interactive. Under
`-WhatIf`, skip the "Thank you for installing/updating" messages and
`InstallModules` (`Install-Module` honours `-WhatIf` itself, but saying
"installed" would be false). Test: W1 and W2 must pass, and every mock of a
changing command must record zero calls (or a `WhatIf` flag) under
`-WhatIf`.

### MF4. `wevtutil` failures are reported as success (`:199`, `:211`, `:215`). Confirmed.

**What:** `Start-Process -Wait` without `-PassThru` neither fails nor sets
`$LASTEXITCODE` when the child exits non-zero, so a failed `im` (for example
a bad manifest, or a provider registered elsewhere) still ends with "Thank
you for installing the One Zero One Windows event log provider."

**Evidence:** `r-small.ps1` on 5.1: `cmd /c exit 5` via `Start-Process
-Wait` gives no output, `$?` True, `$LASTEXITCODE` 0; with `-PassThru`,
`ExitCode` 5; with the call operator, `$LASTEXITCODE` 5. T8: with `im`
failing, the provider stayed unregistered and the success message was
logged.

**Fix:** call `wevtutil` with the call operator through
`Invoke-OZOWevtutil` (MF3), which returns `$false` on a non-zero exit code;
each caller logs an Error naming the operation and the code, stops, and the
script exits 1 (MF6). The call operator also avoids the 5.1 `-PassThru`
null-`ExitCode` trap and the hand-built quoting at `:199`, `:211`, `:215`:

```powershell
# Install the manifest
If ((Invoke-OZOWevtutil -Path $Configuration.wEvtUtilPath -ArgumentList "im", $Configuration.manifestPath -Target $Configuration.providerName) -eq $false) {
    Write-OZOProvider -Message ("wevtutil im failed with exit code " + $LASTEXITCODE + ".") -Level "Error"
    return $false
}
```

### MF5. OZOLogger is never installed or updated in a normal run (`:222`, `:240-243`). Confirmed.

**What:** `Get-Module -Name OZOLogger` without `-ListAvailable` only sees
modules **imported in the current session**. In a fresh `powershell.exe`
(how operators and OZO-Lab's build run it) it's empty whether OZOLogger is
installed or not, so the `Else` branch logs "The OZOLogger module is not
available." and does nothing. D3 says the script installs or updates it; in
practice it never does, unless the caller had already imported it.

**Evidence:** `r-small.ps1` in a fresh 5.1 process on this workstation:
`Get-Module -ListAvailable` True, line-222 form False. M1 (installed, not
imported: no update), M2 (not installed: no install), M3 (imported: update
happens).

**Fix:** (how it installs, pinning and verification are PaulBlart's call;
this is only the functional part)

```powershell
# Determine if the module is installed on this machine (not just imported in this session)
If ($null -ne (Get-Module -Name $module -ListAvailable)) {
    # Installed; try to update it (falls back to Install-Module as today)
    ...
} Else {
    # Not installed; try to install it
    Try {
        Install-Module -Name $module -ErrorAction Stop
        Write-OZOProvider -Message ("Installed the " + $module + " module.") -Level "Information"
    } Catch {
        Write-OZOProvider -Message ("Unable to install the " + $module + " module: " + $_.Exception.Message) -Level "Warning"
    }
}
```

Whether a module install failure should make the script exit 1 is a
question for the human (see the end).

### MF6. The script exits 0 on every failure, including ARM64 (`:312-324`). New; confirmed.

**What:** there is no `exit` anywhere. Every outcome, success or failure, is
exit code 0, against the OZO contract (0 success, 1 failure) and D2 ("a
message and exit 1" for ARM64). Exceptions from the class constructors are
only statement-terminating at script level (`[OZOESConfiguration]::new` at
`:312`, `[OESMain]::new` at `:320`), so the script carries on and exits 0.

**Evidence:** real `powershell.exe -File` runs (`child\`): ARM64
(Architecture 12) logged "Processor is not supported." and "Configuration
did not validate." then **exit 0**; two-socket x64 threw at `:62` then
**exit 0**; `-WhatIf` with a failing `WriteAllBytes`, **exit 0**.

**Fix:** a single exit point at the end of the script. The decision and
action code return `$true`/`$false` instead of only logging:

```powershell
# MAIN
Try {
    $configuration = [OZOESConfiguration]::new($dllx86Base64, $dllx64Base64, $manifestXML)
    # Determine if the configuration validates
    If ($configuration.Validates -eq $false) {
        Write-OZOProvider -Message "Configuration did not validate." -Level "Error"
        exit 1
    }
    # Determine if the requested action succeeded
    If ((Invoke-OZOProviderAction -Configuration $configuration -Remove:$Remove) -eq $true) { exit 0 } Else { exit 1 }
} Catch {
    Write-OZOProvider -Message ("Unexpected error: " + $_.Exception.Message) -Level "Error"
    exit 1
}
```

The ARM64 message should name what was found and what's supported, for
example "Processor architecture 12 (ARM64) is not supported; this script
supports x86 and x64." The ImportExcel `exit`-becomes-0 quirk in the
team's pitfalls doesn't apply (no `#Requires -Modules`), but a test should
still run the real file with `powershell.exe -File` and assert the exit
code. Backwards compatibility: callers that ignore the exit code are
unaffected; callers that check it start seeing 1 where the script
previously failed quietly, which is the point.

### MF7. On a multi-socket machine the script fails and installs nothing (`:46`, `:62`). Confirmed (was a should-fix hypothesis).

**What:** `Get-CimInstance -ClassName CIM_Processor` returns one object per
socket; `.Architecture` then enumerates to an array, and assigning an array
to the `[Int16]` property throws "Cannot convert the System.Object[] value
... to type System.Int16". The constructor fails, nothing is installed, the
script exits 0 (MF6). Two-socket servers are common, and these scripts are
aimed at servers.

**Evidence:** T10 (Architecture 9, 9) in Pester; the `child\` `-File` run
(same exception, exit 0).

**Fix:**

```powershell
# Get the distinct processor architectures (one CIM_Processor object per socket)
[Object[]] $architectures = @(Get-CimInstance -ClassName CIM_Processor -ErrorAction Stop | Select-Object -ExpandProperty Architecture -Unique)
# Determine if every processor reports the same architecture; a mixed or empty answer is unsupported
If ($architectures.Count -eq 1) { $this.processorArch = $architectures[0] } Else { $this.processorArch = -1 }
```

`-1` matches neither 0 nor 9, so `ValidateEnvironment` rejects it with the
existing message. Tests: x86 (0), x64 (9), ARM64 (12, exit 1), two-socket
(9, 9), and a `Get-CimInstance` failure (exit 1).

### MF8. An update unregisters the provider before it knows it can write the new files (`:170-174`, `:189-217`). New; mechanism confirmed, real-world trigger a hypothesis.

**What:** the update path is `RemoveProvider` (`wevtutil um`) then
`AddProvider` (write the DLL, write the manifest, `im`, `sl`). If writing
the DLL fails after `um`, the method throws, `im` never runs, and the
machine is left with **no** "One Zero One" provider: every OZO script's
logging falls back to `Microsoft-Windows-PowerShell` 4100, and the script
exits 0. Today this path is reachable only when the provider is registered
and a file is missing; once MF1 is fixed it becomes the normal update path.

**Evidence:** T11: provider registered, manifest missing (so the update path
runs), DLL held open for reading by another handle (writers blocked):
`um` ran, then `WriteAllBytes` threw "being used by another process", and
the provider ended up unregistered. Whether the Event Log service or an open
Event Viewer really holds the message DLL like this is a **Hypothesis** I
couldn't test unelevated (see "For Linny").

**Fix:** do everything that can fail before `um`, and try to restore the
registration if a later step fails:

```powershell
# Stage the new files next to the old ones; nothing is unregistered if this fails
Write-OZOProviderFile -Path ($Configuration.dllPath + ".new") -Bytes ([System.Convert]::FromBase64String($Configuration.dllBase64))
# Determine if the installed DLL can be replaced before unregistering anything
Try {
    $stream = [System.IO.File]::Open($Configuration.dllPath, "Open", "ReadWrite", "None"); $stream.Dispose()
} Catch {
    Write-OZOProvider -Message ("The installed DLL is in use; close Event Viewer and run again. " + $_.Exception.Message) -Level "Error"
    return $false
}
# Unregister, replace, register; if a step after um fails, re-register what is on disk and report failure
```

## Should fix

### SF1. `Set-Variable -Name $Global:oesConfiguration -Option ReadOnly` doesn't protect anything (`:318`). Confirmed.

**What:** `-Name` receives the object, which becomes its type name, so the
line creates a new, empty, read-only script variable called
`OZOESConfiguration`. The configuration itself stays writable. You can see it
in every `-WhatIf` run: "What if: Performing the operation "Set variable" on
target "Name: OZOESConfiguration Value: "".

**Evidence:** `r-small.ps1` on 5.1: a variable named after the class, value
`$null`; the real object's properties and the global itself still writable.

**Fix: delete the line; don't "correct" it.** The repro shows that the
"obvious" fix, `Set-Variable -Name oesConfiguration -Scope Global -Option
ReadOnly`, makes a second run in the same session fail with "Cannot
overwrite variable oesConfiguration because it is read-only or constant."
Passing the configuration as a parameter (SF2) makes read-only moot.

### SF2. Global state: left behind in the caller's session, and reused after a failed run (`:166-221`, `:312-318`). Confirmed.

**What:** the configuration lives in `$Global:oesConfiguration`, which the
`OESMain` methods read. It survives the script (G1), and because the
constructor's failure at `:312` is only statement-terminating, a second run
in the same session whose construction fails carries on at `:314` with the
**previous** run's configuration and acts on it. All 27 PSScriptAnalyzer
warnings (`PSAvoidGlobalVars`) are this.

**Evidence:** G1 (the global remains after the script). A two-run
`powershell.exe -Command` session with no `try` (`child\launch.ps1
-TwoRunsSameSession`): run 2 failed construction on a two-socket probe, then
logged "Adding provider." and attempted the DLL write using run 1's
configuration. (G2 in Pester passes only because Pester's `try` stops the
script at the exception, which is exactly what a real caller doesn't get.)

**Fix:** a local `$configuration`, passed as a parameter to the functions
that act on it (plan section (d), option 1); the `Try`/`exit 1` in MF6 also
stops the "carry on after a failed constructor" path.

### SF3. `-Remove` with the install folder missing never unregisters (`:192-197`). Confirmed.

**What:** when the manifest is missing, `RemoveProvider` writes the payload
manifest to `manifestPath` with `Out-File`, which throws if the folder
doesn't exist. The exception leaves the method before `wevtutil um`, so the
provider stays registered; the script exits 0.

**Evidence:** T7: "Could not find a part of the path ...\ozo-messages.man",
no `um` call.

**Fix:** use a temporary file rather than recreating the folder being
removed:

```powershell
# Determine if the installed manifest is missing
If ((Test-Path -LiteralPath $Configuration.manifestPath -PathType Leaf) -eq $false) {
    # Unregister using a temporary copy of the payload manifest (same provider GUID)
    $manifestToUse = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("ozo-messages-" + [Guid]::NewGuid().ToString("N") + ".man")
    $Configuration.manifestXML | Out-File -LiteralPath $manifestToUse
}
```

and remove the temporary file in a `Finally`.

### SF4. `-Remove` leaves the DLL, manifest and folder in Program Files (`:189-200`). Confirmed; needs the human's decision.

**What:** removal only runs `wevtutil um`; `ozo-messages.dll`,
`ozo-messages.man` and `%ProgramFiles%\One Zero One\OZO-Windows-Event-Log-Provider\`
stay. Harmless to the next install, but not what operators expect from
"Removes the 'One Zero One' provider."

**Evidence:** T5.

**Fix (if the human agrees):** after a successful `um`, remove the
provider's folder, and the parent `One Zero One` folder only if it's then
empty (other OZO software may use it). A failure to delete (for example the
DLL still loaded) is a Warning, not a failure: the provider itself is gone.
This changes what `-Remove` does on disk, hence the question.

### SF5. When the provider is already current, OZOLogger is never ensured (`:181-182`). Confirmed; needs the human's decision.

**What:** `InstallModules` runs only on install and update. On a machine
where the provider is up to date but OZOLogger is missing or old (for
example the provider was installed by an older version, or OZOLogger was
removed), the script skips everything. D3 says the script "keeps installing
(or updating) the OZOLogger module ... when it runs".

**Evidence:** M4.

**Fix (if the human agrees):** run the module step on the Skip path too
(still not on `-Remove`, and not under `-WhatIf`).

### SF6. Add `#Requires -Version 5.1` and `Set-StrictMode -Version Latest` (`:1`, after `:35`). Checked.

**What:** D4 asks for `#Requires -Version 5.1`. The script has no strict
mode.

**Evidence:** the harness run with `Set-StrictMode -Version Latest` inserted
after the `param` block gave the same results as without it, with no new
errors, on every path exercised (install, skip, update, remove, ARM64,
`-WhatIf`, modules). Parse checks pass on 5.1 and 7.6.10 today.

**Fix:**

```powershell
#Requires -RunAsAdministrator
#Requires -Version 5.1
...
param (...)
Set-StrictMode -Version Latest
```

`#Requires -Version 5.1` alone still lets `pwsh` run the script; see the
question about `-PSEdition Desktop`.

### SF7. Add a `PSScriptAnalyzerSettings.psd1`; fix trailing whitespace. Ran.

**What:** no settings file. Baseline today, PSScriptAnalyzer 1.25.0 on both
5.1 and 7.6.10, unchanged from 2026-12-04: 27 Warning `PSAvoidGlobalVars`
(`:166-321`, all SF2) and 4 Information `PSAvoidTrailingWhitespace`
(`:13`, `:20`, `:23`, `:31`). The `PSShouldProcess` rule didn't flag the
unused `SupportsShouldProcess` on this script (observed), so MF3 needs a
test, not the analyser, to stay fixed.

**Fix:** settings in the repo root, used by the README command and CI:

```powershell
@{
    Severity     = @("Error", "Warning", "Information")
    ExcludeRules = @()
}
```

then `Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1`.
After SF2 the global-variable warnings go; no suppressions should be needed.

### SF8. `Write-OZOProvider` (`:249-267`): unvalidated level, unguarded fallback.

**What:**
- `-Level` accepts anything; `default` quietly maps a typo to Information.
- The fallback `New-WinEvent` (`:265`) has no `Try`: if it fails too, a
  logging call raises an error into whatever was running.
- During an update the "One Zero One" provider is briefly unregistered, so
  the messages in that window go to the fallback (expected, but worth a
  comment).
- The positional payload at `:265` is **not** a bug (C2).

**Fix:**

```powershell
Function Write-OZOProvider {
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Message,
        [Parameter(Mandatory = $false)][ValidateSet("Information", "Warning", "Error")][String] $Level = "Information"
    )
    ...
    Try {
        New-WinEvent -ProviderName "One Zero One" -Id $Id -Payload $scriptName, $Message -ErrorAction Stop
    } Catch {
        Try {
            New-WinEvent -ProviderName "Microsoft-Windows-PowerShell" -Id 4100 -Payload $scriptName, "Script output.", $Message -ErrorAction Stop
        } Catch {
            Write-Warning -Message ("Unable to write to the event log: " + $Message)
        }
    }
}
```

### SF9. The run-time module install will usually fail or prompt on a clean 5.1 machine (`:219-245`). Inferred; not reproduced.

**What (functional only; safety is PaulBlart's):** on a clean Windows
PowerShell 5.1, `Install-Module` first wants the NuGet provider
(bootstrap prompt), then warns that PSGallery is an untrusted repository
(prompt), and on older builds may fail to reach the Gallery without TLS 1.2.
The script calls itself non-interactive: in a `-NonInteractive` host those
prompts throw (caught, logged as "Unable to install"), and in an interactive
host they stop and wait. Not reproduced: I didn't want to run a real
`Install-Module`, and this workstation has PowerShellGet 2.2.5 and NuGet
already.

**Fix:** decide with PaulBlart's findings; functionally, whatever replaces
it must not prompt (for example installing the NuGet provider explicitly
and passing the repository), and must log why it failed. To verify on the
lab client VM, not here.

## Consider

- **C1. Embedded DLLs with no hash or signature check (`:271-272`).**
  PaulBlart's; see `security-review-2026-12-12.md`.
- **C2. Fallback `New-WinEvent` positional payload (`:265`). Refuted.**
  `Payload` is position 2 on 5.1 and 7, so `-Id 4100 a,b,c` binds the array
  to `-Payload`, and event 4100's template has three fields (ContextInfo,
  UserData, Payload), matching the three values (`facts.ps1`). Naming
  `-Payload` (SF8) is only for readability.
- **C3. Prefer the call operator to `Start-Process` for `wevtutil`** (`:199`,
  `:211`, `:215`): reliable `$LASTEXITCODE`, no hand-built quoting, output
  can go to `Write-Verbose`. Done by MF3/MF4's `Invoke-OZOWevtutil`.
- **C4. Every `Get-WinEvent -ListProvider` failure means "not installed"
  (`:89-97`).** An Event Log service problem or access error also leads to
  an install attempt. Consider checking the exception type or message, or
  the publisher key, and failing on anything other than "not found".
- **C5. `(dllChanged -And manifestChanged) -eq $false` at `:181`** reads as
  "skip if not both changed", which is wrong in intent; it's only right
  because the earlier branch catches the either-changed case, and the
  `Else` at `:183-186` is unreachable. `Get-OZOProviderAction` (MF2)
  replaces both.
- **C6. The Skip path doesn't check that the Operational channel is still
  enabled.** If someone disabled it, re-running the script won't repair it.
  An idempotent `wevtutil sl ... /e:true` on Skip would. Question for Linny.
- **C7. CPU versus OS architecture (`:62`).** `CIM_Processor.Architecture`
  describes the processor, so 32-bit Windows on an x64 processor would get
  the x64 DLL (**Inferred** from the property's meaning). Whether a
  resource-only message DLL's bitness matters at all to the Event Log
  service is a **Hypothesis**. If it does, choose the DLL by
  `[Environment]::Is64BitOperatingSystem` and keep CIM only to reject ARM64.
- **C8. `-Path` where `-LiteralPath` is meant** (`:117`, `:140`, `:144`,
  `:192`). The paths are fixed and contain no wildcards today, so it's style,
  but `-LiteralPath` is the house habit for paths.
- **C9. Help and comments** (`.SYNOPSIS` "See description.", no
  `.EXAMPLE`, `-WhatIf`/exit codes undocumented): plan section (c), Commela.
  The typed `[PSCustomObject]$Global:oesConfiguration` cast at `:312` is a
  harmless oddity that goes with SF2.

## Testability: plan section (d), option 1 or 2

**Spike** (`spike\`, Pester 6.2.0, 5.1.26100 and 7.6.10): a script with a
class constructor calling `Get-CimInstance` and a script function calling
`New-WinEvent`, and a hidden method calling `Start-Process` and
`Install-Module`, run with `&` from a Pester `BeforeAll`. All four mocks were
reached, 4 of 4 on both editions. The full harness then ran the **real
script's** classes under the same mocks. So the hypothesis behind option 2
(mocks may not reach class methods, so calls must be injected as script
blocks) is refuted.

**Recommendation: option 1**, with what the harness taught us:

1. Move the decision into `Get-OZOProviderAction` (MF2) and the actions into
   functions that take `$Configuration` as a parameter (SF2). Keep the
   configuration class if the human likes it; it works under mocks.
2. Put every change behind a thin function (`Invoke-OZOWevtutil`,
   `Write-OZOProviderFile`, MF3). That's needed anyway for `-WhatIf`, and it
   matters for tests: `[System.IO.File]::WriteAllBytes` can't be mocked. In
   this review it was contained only by redirecting `$env:ProgramFiles`
   in-process, a single safety layer that a regression could bypass.
3. Two kinds of test, both unelevated:
   - **Unit:** load the functions from the real file by AST and test them
     directly (the decision table, comparisons, architecture probe,
     wevtutil exit-code handling).
   - **Whole-script:** run a sandbox copy with only line 1 removed (assert
     that line 1 is exactly `#Requires -RunAsAdministrator` so the copy
     can't drift) under Pester mocks, as `harness\truth-table.Tests.ps1`
     does. Its 19 tests are a ready starting point: 13 fail on the old code
     as they should; of the 6 that pass, W1 and G2 pass for the wrong
     reason (an exception, and Pester's `try`) and need tightening. Exit codes need a real
     `powershell.exe -File` run of a stubbed copy, because Pester's `try`
     hides what a caller without one sees (G2 passed in Pester but the bug
     was real).
   - Mocks of commands that change the machine get a canary assertion
     (`Should -Invoke ... -Scope Describe` or per `It`), and the `$env:`
     redirect stays as a second layer.

Option 2 would add script-block injection the tests don't need and make the
script harder to read. Option 1 keeps the single-file Gallery shape and the
same command line.

## Questions for the human

1. **`-Remove` and the files (SF4):** should `-Remove` also delete the DLL,
   manifest and the provider's folder (and the `One Zero One` folder if
   empty)? It changes what removal does on disk.
2. **OZOLogger on every run (SF5):** should the script install or update
   OZOLogger even when the provider is already current, as D3 reads?
3. **Module install failure and the exit code (MF5, MF6):** if the provider
   step succeeds but OZOLogger can't be installed, exit 0 with a Warning (my
   suggestion: the provider is the script's main job) or exit 1?
4. **`-Remove` on a machine without the provider (MF2):** exit 0 with "nothing
   to remove" (my suggestion: idempotent) or exit 1?
5. **PowerShell 7 (D4):** add `#Requires -PSEdition Desktop` so `pwsh`
   refuses to run it (it still parses there), or only `#Requires -Version
   5.1`, which lets 7 run it unsupported?

## For Linny

- Does the Event Log service (or an open Event Viewer) hold
  `ozo-messages.dll` so it can't be overwritten while registered? That
  decides how likely MF8 is in practice; T11 shows what happens if it does.
  Best checked on the lab client VM.
- After `wevtutil um`, is anything left under the WINEVT publishers and
  channels keys, and should `-Remove` clean it?
- Should the Skip path re-enable the Operational channel (C6), and are its
  default size and retention right for OZO's use?
- Does a resource-only message DLL's bitness matter to the Event Log service
  (C7)?

## For Commela

After the fixes: plan section (c), plus documenting the exit codes (0, 1),
`-WhatIf`, what `-Remove` does (depending on question 1), and the new
functions' comment-based help in the OZO house style.
