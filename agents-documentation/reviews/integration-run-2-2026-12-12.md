# Integration run 2 on the AD lab client (2026-12-12, Pshelly)

Version 1.1.0 as finished but not committed (D13, D14, D15), on top of
`b39bd9e`. The script's SHA256 on the client matched the working tree's:
`EAC6DF5CF2CF271D9AD16C5018AFF8C4774077118F8B6094091FB772795315D2`.
Neither the script nor the tests were changed.

- **Client:** `WIN-E8DC4EMS8HS`, 172.16.1.101, Windows PowerShell
  5.1.26100.10248, Pester 5.9.2, over PowerShell Direct as
  `CONTOSO\Administrator` (elevated).
- **Copy and logs:** `C:\Work\OZO-WELPS\110-run2` (`integration.log`). The
  findings file is
  `C:\Users\Administrator.CONTOSO\AppData\Local\Temp\ozo-wel-integration-findings-20261213-015645.txt`.
- **Command,** in a child process from the copy's root:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-IntegrationTests.ps1 -LabComputerName $env:COMPUTERNAME`.
  Exit 0, 01:56:40 to 01:58:17 by the client's clock.
- **Result: 13 of 13 passed** (I1 to I11, with I7b and I8b), in 85.78 s.
  This is Pshelly's run, not audited by Contesta.

All times below are by the client's clock.

## Before the run: what was moved aside

The client started as the lab notes describe. Provider 1.0.1 was registered,
with its channel enabled at 1,052,672 bytes. OZOLogger 1.1.0 and 1.2.1 and
NuGet 2.8.5.208 were installed for all users. There was no per-user NuGet:
`%LOCALAPPDATA%\PackageManagement\ProviderAssemblies` existed (created
2026-12-08) but was empty.

Everything went to `C:\OZO-Aside\run2-2026-12-12\`:

| Moved or copied | To |
|---|---|
| `C:\Program Files\WindowsPowerShell\Modules\OZOLogger` (1.1.0 and 1.2.1), **moved** | `OZOLogger\` |
| `C:\Program Files\PackageManagement\ProviderAssemblies\nuget` (2.8.5.208), **moved** | `nuget-allusers\nuget\` |
| Provider 1.0.1's `ozo-messages.dll` (`175EFEFD...D9F1A9`) and `ozo-messages.man` (`28133054...5BF302`, 4,818 bytes), **copied** | `provider-1.0.1\` |

- The NuGet copy that was set aside had SHA256
  `DE2EBFE08D13AB88EFC596DCC2AA39982EBC61366A6A222789FADF8F902EFC4A`, a Valid
  signature by Microsoft Corporation, thumbprint
  `98ED99A67886D020C564923B7DF25E9AC019DF26`.
- **Precondition checked:** a new elevated 5.1 process (PID 2280) found 0
  NuGet providers with `Get-PackageProvider -Name NuGet -ListAvailable`.
  The only providers were msi, msu, PowerShellGet 1.0.0.1 and Programs.
  `Get-Module OZOLogger -ListAvailable` found nothing.

## Per-test results

The evidence is the One Zero One `.evtx`, read by its event properties
because the provider was gone afterwards, and the PowerShell/Operational log
(event 4100).

| Test | Result | Evidence |
|---|---|---|
| I1 `-Remove` of the 1.0.1 install | Pass | Exit 0. The DLL was already mapped, only about 5 minutes after boot. The delete failed at 01:56:59.36, the retry 2 s later (01:57:01.39) also failed, and the "run this script with -Remove again later" warning was logged at 01:57:01.45. Provider removed; the folder was kept. |
| I2 install | Pass | Exit 0. Files are the payload; channel enabled at 20,971,520 bytes. The install went into the leftover folder: the DLL's bytes were the same as 1.0.1's x64 DLL, so only the manifest was written. **The script installed NuGet** (01:57:14.33, "Installed the NuGet package provider for all users"), then **installed OZOLogger 1.2.1** (01:57:20.38, "after checking its signatures"). |
| I3 event formatted from the DLL | Pass | After formatting, the DLL can't be opened for writing or overwritten in place: the service maps it. |
| I4 idempotent | Pass | Exit 0, DLL not rewritten. |
| **I5 `-WhatIf`** | **Pass** | **Exit 0 with OZOLogger 1.2.1 installed**: it was installed by I2 at 01:57:20, before I5 ran at 01:57:29, so the precondition held and no second run was needed. The channel stayed disabled. The D13 Bug 2 fix (`Get-OZOFileSha256`) works under real `-File -WhatIf`. |
| **I6** warning after enabling | **Pass** | Event 1001 "The channel One Zero One/Operational was disabled, so this script enabled it again." at 01:57:32.016, **stored in the channel**, which means it was enabled when the warning was written; "Enabled the channel ..." followed at 01:57:32.029. D13 Bug 1 is fixed. |
| I7 update keeps a larger size | Pass | Exit 0, payload DLL, 52,428,800 bytes kept. One `.old` left, with the warning "...the next run of this script deletes it" (01:57:35.76). |
| **I7b** update with the DLL mapped | **Pass** | Mapped beforehand: True. One `.old` left (`ozo-messages.dll.old-d9456c44...`), 1 delete warning. **The second run, on the already-current path, left 0 `.old` files** (D13 `.old` clearing). It also removed I7's `.old`. |
| I8 32-bit relaunch | Pass | Exit 0; "relaunching" logged; "64-bit Windows PowerShell finished with exit code 0"; no `Program Files (x86)\One Zero One`. |
| I8b 32-bit `-Remove` and install | Pass | Both exit 0. **The `-Remove` delete failed at 01:57:55.79 and the retry 2 s later succeeded**: no further error, no warning, "Provider removed." at 01:57:57.90. Relaunch messages: 1 in each log. |
| **I9** OZOLogger and NuGet | **Pass** | Findings: "OZOLogger 1.2.1 installed for all users: True; ...; **NuGet provider installed by the script: True**; NuGet warning: False". Its "Gallery warning: True" is **stale**: no "Unable to download" event exists in this run's window. See finding F1. |
| **I10** `-Remove` | **Pass** | Exit 0. The delete failed at 01:58:08.45, **the retry 2.0 s later (01:58:10.46) failed too**, then the warning at 01:58:10.51. Afterwards the folder exists, the publisher and channel keys are gone, and the `.evtx` stays (as in run 1). |
| **I11** second `-Remove` | **Pass** | Exit 0. "Removed the leftover provider folder C:\Program Files\One Zero One\OZO-Windows-Event-Log-Provider." at 01:58:13.87; folder deleted: True (D14). |

**The 2-second retry (D13):** it ran each of the 3 times the first delete
failed (I1, I8b, I10). It was enough once (I8b). Twice the DLL was still
mapped after 2 s, and the warning plus a later `-Remove` (I11) covered it.
That matches run 1's observation that the mapping can last several seconds.
Nothing here argues for a longer wait, since the second `-Remove` path
works; that's a judgement for the consultant.

## NuGet provider fetched by the script (step 3)

`C:\Program Files\PackageManagement\ProviderAssemblies\nuget\2.8.5.208\Microsoft.PackageManagement.NuGetProvider.dll`,
as downloaded during I2:

- SHA256 `DE2EBFE08D13AB88EFC596DCC2AA39982EBC61366A6A222789FADF8F902EFC4A`:
  **matches** PaulBlart's workstation copy and the copy set aside.
- Authenticode **Valid**. Signer `CN=Microsoft Corporation, OU=MOPR,
  O=Microsoft Corporation, L=Redmond, S=Washington, C=US`, thumbprint
  `98ED99A67886D020C564923B7DF25E9AC019DF26` (**matches**). Issuer
  `CN=Microsoft Code Signing PCA`. Timestamped by Microsoft Time-Stamp
  Service.
- Size 174,256 bytes.

## R2 junction check (step 4, manual)

- **Setup:** `C:\Program Files\One Zero One\OZO-Windows-Event-Log-Provider`
  was a junction (`mklink /J`) to
  `C:\OZO-Aside\run2-2026-12-12\junction-target`, which held `canary.txt`
  and a fake `ozo-messages.dll`. No provider was registered.
- **`-Remove`:** exit 0. Logged "Provider does not exist." and then "The
  provider isn't registered, but its folder ... wasn't deleted, because ...
  is a link or junction ...".
- **After:** the junction, the parent folder and both target files were all
  intact. **R2 passes.**
- **Cleanup:** the junction was removed with `cmd /c rmdir` (the target
  files survived), and the empty `One Zero One` folder with
  `[IO.Directory]::Delete($path, $false)`.

## Restored (step 5)

- **NuGet:** the new copy's hash matched the copy set aside, so **the new
  one stays**.
- **OZOLogger:** the run's fresh 1.2.1 went to `from-run2\OZOLogger\`. The
  original folder, with 1.1.0 and 1.2.1, was moved back unchanged.
  - The fresh 1.2.1 had the same `LICENSE`, `.psd1` and `.psm1` as the
    original.
  - Only `PSGetModuleInfo.xml` differed, as expected: PowerShellGet rewrites
    it on every save.
- **Provider 1.0.1:** both files copied back, `wevtutil im` (exit 0),
  `wevtutil sl "One Zero One/Operational" /e:true /ms:1052672` (exit 0).
  Registered, enabled, 1,052,672 bytes, file hashes as before. A test event
  was formatted.
- **Confirmed** in a new process (PID 5088):
  `Get-PackageProvider -Name NuGet -ListAvailable` shows NuGet 2.8.5.208 at
  the all-users path; `Get-Module OZOLogger -ListAvailable` shows 1.2.1 and
  1.1.0. No hidden `.save` or `.verify` folders remain, and there is no
  `Program Files (x86)\One Zero One`.

**What differs from before:**

- The NuGet DLL and folder are new files with the same hash.
- The provider folder and its files have new timestamps.
- The One Zero One log holds this run's events, plus one
  "integration-run-2" event from the restore check.
- The PowerShell/Operational log holds this run's 4100 events.
- New leftovers, safe to delete: `C:\Work\OZO-WELPS\110-run2` and
  `C:\OZO-Aside\run2-2026-12-12` (the copies set aside, the fresh OZOLogger
  and the junction target).

Both VMs were shut down cleanly afterwards (client first, then DC); they were
Off before. Evaluation left: client 122,645 minutes (about 85 days), DC
252,233 minutes (about 175 days).

## Findings

**F1 (should fix, tests; not changed): I9 and I6 can pass on events from
earlier runs.**

- **Where:** `Tests/Integration/Provider.Integration.Tests.ps1:160-164` (I9)
  and `:92` (I6).
- **What:** both search the newest 200 (I9) or 30 (I6) events of the
  channel, with no time filter. The channel keeps its history across
  `-Remove` and reinstall (228 events after I8b in this run). So
  `$Warned` / `$NuGetWarned` / `$NuGetInstalled` in I9, and the 1001 match
  in I6, can come from an earlier run.
  - In this run, I9's "Gallery warning: True" is exactly that: there is no
    such event since 01:56:40.
  - I9's assertion `($Installed -or $Warned -or $NuGetWarned)` can therefore
    pass on a stale warning even when this run neither installed nor
    warned.
  - The verdicts above don't depend on it: they rest on the timestamped
    events listed.
- **Fix:** set `$script:RunStart = Get-Date` in `BeforeAll`, filter I9's
  events with `TimeCreated -ge $script:RunStart`, and give I6 its own
  `$Start` (as I7b already does). For I6 this run is still sound: run 1's
  I6 warnings were lost (the channel was disabled), so the stored 1001 at
  01:57:32 can only be this run's. But a later rerun would find this run's
  event, and with a time filter "the warning was stored" would prove what
  D13 Bug 1 claims every time.

**F2 (nit, tests): I10 doesn't record whether the retry happened.** The
retry is visible only as 4100 entries in the PowerShell log
(`RemoveFileSystemItemUnAuthorizedAccess`, 2 s apart). Optionally, add to
I10's finding the count of those since a `$Start`, or of "-Remove again
later" warnings.

**F3 (informational, odd but harmless): the PowerShell/Operational log is
noisy during install and remove.**

- Windows PowerShell 5.1 on the client logs a 4100 Warning for every error
  the script catches. That includes `Remove-Item -ErrorAction Stop` inside
  `Try` (two identical entries per failure), `Get-WinEvent -ErrorAction
  Stop`, and each `New-WinEvent` to the unregistered "One Zero One" provider
  ("No provider found with name One Zero One.") before
  `Write-OZOProvider`'s fallback.
- It also logs "Error Message = System error." at the end of every run,
  `-WhatIf` included, even when the exit code is 0.
- No PowerShell logging policy is set
  (`HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell` is empty).
- **Inferred:** this is the engine's own error logging, not something the
  script does. Not researched further. An operator reading the PowerShell
  log after an install could take the entries for failures. A sentence in
  the README might help (**For Commela**, if the consultant agrees).
- Not added to the shared pitfalls file: the cause isn't confirmed.

**F4 (informational): the service maps the DLL soon after boot.** I1 found
1.0.1's DLL mapped about 5 minutes after a cold start, with no events read
by the test. Other software, or the system, formats One Zero One events (or
loads the publisher's metadata) on its own. So "writing without reading
doesn't map it" (run 1) holds only on a quiet machine. The script handles
both cases.

## For the consultant

- Every result D13, D14 and D15 needed from the lab is in: I5, I6, I7/I7b,
  I9 (NuGet installed by the script), the retry, I11, and R2.
- F1 is a test-quality fix, not a script bug. Pshelly can make it test-first
  if the human wants; Contesta's audit may flag it too.
- The NuGet hash and signer match PaulBlart's, which is relevant to D15's
  option B.
