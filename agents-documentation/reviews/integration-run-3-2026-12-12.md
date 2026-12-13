# Integration run 3 on the AD lab client (2026-12-12, Pshelly)

Version 1.1.0 as committed at `d192c68` on `development`. The only purpose
of this run was to check, on a real machine, Pshelly's fixes F1 and F2 (from
[run 2](integration-run-2-2026-12-12.md)) to
`Tests/Integration/Provider.Integration.Tests.ps1`. The script and the tests
were used exactly as committed, and neither was changed.

- **Hashes on the client match the working tree:**
  - Script: `69F658BCF0497DF5BC734CFC8A1BC97F3B48C4B996848A3A0AED39A4BB652F09`.
  - Test file: `F0D23E1EE36ED589EB29CEB04496EAC76361C0BA66A4823D6A95745B7D17F149`.
- **How the copy was made:** the 52 files from `git ls-files`, copied from
  the clean working tree. `git archive` can't be used for this, because
  `.gitattributes` marks `Tests/` as `export-ignore`.
- **Client:** `WIN-E8DC4EMS8HS`, 172.16.1.101, Windows PowerShell
  5.1.26100.10248, Pester 5.9.2. Reached over PowerShell Direct as
  `CONTOSO\Administrator` (elevated). Time zone UTC.
- **Copy and logs:** `C:\Work\OZO-WELPS\110-run3` (`integration.log`). The
  findings file is
  `C:\Users\Administrator.CONTOSO\AppData\Local\Temp\ozo-wel-integration-findings-20261213-022119.txt`.
- **Command,** in a child process from the copy's root:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-IntegrationTests.ps1 -LabComputerName $env:COMPUTERNAME`.
  Exit 0, from 02:21:15 to 02:22:52 UTC.
- **Result: 13 of 13 passed** (I1 to I11, plus I7b and I8b), in 86.54 s.
  This is Pshelly's run. Contesta hasn't audited it.

All times below are UTC, by the client's clock.

## Before the run: what was moved aside

The client was in the state run 2 restored it to:

- Provider 1.0.1 registered, with its channel enabled at 1,052,672 bytes and
  234 events in it.
- `ozo-messages.dll` with hash `175EFEFD...D9F1A9` and
  `ozo-messages.man` with hash `28133054...5BF302`.
- OZOLogger 1.1.0 and 1.2.1, and NuGet 2.8.5.208 (`DE2EBFE0...EFC4A`),
  both installed for all users.
- No per-user NuGet, and no `Program Files (x86)\One Zero One`.

Everything went to `C:\OZO-Aside\run3-2026-12-12\`:

| Moved or copied | To |
|---|---|
| `C:\Program Files\WindowsPowerShell\Modules\OZOLogger` (1.1.0 and 1.2.1), **moved**. A hash list of every file, hidden ones included, went to `ozologger-before.txt` first | `OZOLogger\` |
| `C:\Program Files\PackageManagement\ProviderAssemblies\nuget` (2.8.5.208, Authenticode Valid, thumbprint `98ED99A6...DF26`), **moved** | `nuget-allusers\nuget\` |
| Provider 1.0.1's `ozo-messages.dll` and `ozo-messages.man`, **copied** | `provider-1.0.1\` |

**Precondition checked.** A new elevated 5.1 process (PID 3752) found:

- 0 NuGet providers. The only providers were msi, msu, PowerShellGet
  1.0.0.1 and Programs.
- No OZOLogger.

## Per-test results

The evidence comes from:

- The test's findings file.
- The One Zero One `.evtx`. The provider was gone after I11, so the file
  was read by its event properties.
- The PowerShell/Operational log (event 4100).

The run window starts at 02:21:15. The test's own `$script:RunStart` is a
few seconds later, after Pester's discovery.

| Test | Result | Evidence |
|---|---|---|
| I1 `-Remove` of the 1.0.1 install | Pass | Exit 0; provider removed. |
| I2 install | Pass | Exit 0. Channel enabled at 20,971,520 bytes. **The script installed NuGet** (02:21:49.494, "Installed the NuGet package provider for all users"), then **OZOLogger 1.2.1** (02:21:55.454, "after checking its signatures"). |
| I3 event formatted from the DLL | Pass | After formatting, the DLL couldn't be opened for writing or overwritten in place: the service maps it. |
| I4 idempotent | Pass | Exit 0; "Provider exists and the configuration has not changed; skipping." at 02:22:00.865. |
| I5 `-WhatIf` | Pass | Exit 0; the channel stayed disabled. |
| **I6** warning after enabling | **Pass** | See F1 below. Event 1001 at 02:22:07.243, then "Enabled the channel ..." at 02:22:07.256. |
| I7 update keeps a larger size | Pass | Exit 0; payload DLL; 52,428,800 bytes kept. **0** `.old` files left (run 2 left 1); see F5. |
| I7b update with the DLL mapped | Pass | Mapped beforehand: True. "There are differences between the manifests", then the provider was added and removed (02:22:15.960 to 02:22:16.610). **0** `.old` files left and 0 delete warnings (run 2: 1 and 1). The second run skipped, and 0 `.old` files were left. |
| I8 32-bit relaunch | Pass | Exit 0; "relaunching" at 02:22:22.372; "64-bit Windows PowerShell finished with exit code 0" at 02:22:25.557. |
| I8b 32-bit `-Remove` and install | Pass | Both exit 0. Relaunch messages: 1 in the One Zero One log and 1 in the PowerShell log. 306 events in the channel after the reinstall. |
| **I9** OZOLogger and NuGet | **Pass** | See F1 below. Finding: "OZOLogger 1.2.1 installed for all users: True; **Gallery warning: False**; NuGet provider installed by the script: True; NuGet warning: False". |
| **I10** `-Remove` | **Pass** | See F2 below. Finding: "failed attempts **2** ..., seconds from the first failure to the last **2.02**, '-Remove again later' warnings **1**". Afterwards the folder exists, the publisher and channel keys are gone, and the `.evtx` stays. |
| I11 second `-Remove` | Pass | Exit 0. Folder deleted: True; 2 matching messages in the PowerShell log (D14). |

## F1: I6 and I9 count only this run's events (works)

**I9.** Its "Gallery warning" is now **False**, and the events in the run
window agree.

- The channel holds 311 events: 234 from before the run and 77 from the
  run.
- Messages before the run that the old I9 would have matched:
  - 6 "Unable to download OZOLogger 1.2.1" events, the newest at
    2026-12-12 23:46:20.450.
  - 1 "Installed the NuGet package provider for all users" event from run 2,
    at 01:57:14.331.
- Messages in the run window:
  - 0 "Unable to download OZOLogger 1.2.1" events.
  - 0 "Unable to install the NuGet package provider" events.
  - 1 "Installed the NuGet package provider for all users" event, at
    02:21:49.494.
- So all three flags in the finding (Gallery warning False, NuGet installed
  True, NuGet warning False) match this run's own events.
- The stale warnings that made run 2 report "Gallery warning: True" are
  still in the channel. The filter now excludes them.

**I6.** The 1001 it counted is this run's.

- The channel holds two "was disabled, so this script enabled it again"
  events:
  - Run 2's, at 01:57:32.016.
  - This run's, at 02:22:07.243.
- I6's `StartTime = $Start` filter can match only the second one.
- The 1001 at 02:22:07.243 falls inside I6's window:
  - I4 logged "skipping" at 02:22:00.865.
  - I5 and I6 took about 3.1 s each.
  - I7's first finding is stamped 02:22:07.
- I6's earlier events ("Environment validated" and the rest) are missing
  from the channel. They were dropped while I5 had the channel disabled.
- The first event the channel stored from that run is the 1001 warning. So
  the warning was written after the channel was enabled again, which is
  exactly what D13 Bug 1 claims. The filtered assertion proves it on every
  rerun now, not only on the first.

## F2: I10 records the retry attempts (works)

- The PowerShell/Operational 4100 events in I10's window show
  `RemoveFileSystemItem...` "Access to the path 'ozo-messages.dll' is
  denied" in two pairs:
  - 02:22:43.108 and 02:22:43.118: the first attempt.
  - 02:22:45.124 and 02:22:45.125: the 2-second retry.
- The engine logs each failure twice, about 10 ms apart. The test counts
  failures less than a second apart as one attempt, so the finding says
  **2** attempts, **2.02** s from the first failure to the last, and **1**
  "-Remove again later" warning. All three agree with the raw log.
- As in run 2, the retry wasn't enough for I10. The DLL was still mapped
  after 2 s, and I11's second `-Remove` deleted the folder (D14).

## Restored

- **NuGet:** the copy the script downloaded during I2 has the same SHA256
  as the one set aside (`DE2EBFE08D13AB88EFC596DCC2AA39982EBC61366A6A222789FADF8F902EFC4A`).
  Its details:
  - 174,256 bytes.
  - Authenticode Valid, signed by `CN=Microsoft Corporation, OU=MOPR, ...`
    with thumbprint `98ED99A67886D020C564923B7DF25E9AC019DF26`, and
    timestamped.

  So **the new one stays**. The copy set aside is still in the aside folder.
- **OZOLogger:**
  - The run's fresh 1.2.1 went to `from-run3\OZOLogger\`.
  - The original folder, with 1.1.0 and 1.2.1, was moved back.
  - A hash list of every file (hidden `PSGetModuleInfo.xml` included)
    matches `ozologger-before.txt` exactly.
  - The fresh 1.2.1's `LICENSE`, `.psd1` and `.psm1` have the same hashes
    as the original's. Only `PSGetModuleInfo.xml` differs, as in run 2.
- **Provider 1.0.1:**
  - Its folder had been deleted by I11, so it was recreated and both files
    were copied back.
  - `wevtutil im` exited 0, and so did
    `wevtutil sl "One Zero One/Operational" /e:true /ms:1052672`.
- **Confirmed in a new process** (PID 4768):
  - NuGet 2.8.5.208 at the all-users path.
  - OZOLogger 1.2.1 and 1.1.0.
  - Provider "One Zero One" registered, its channel enabled at 1,052,672
    bytes, and file hashes as before.
  - A test event ("integration-run-3 restore check ...") was formatted.
  - No `Program Files (x86)\One Zero One`, no hidden `.save` or `.verify`
    folders in `Modules`, and no per-user NuGet.

**What differs from before the run:**

- The NuGet DLL and its folder are new files with the same hash.
- The provider folder and its files have new timestamps.
- The One Zero One log holds this run's events and the one restore-check
  event.
- The PowerShell/Operational log holds this run's 4100 events.
- New leftovers, safe to delete:
  - `C:\Work\OZO-WELPS\110-run3`.
  - `C:\OZO-Aside\run3-2026-12-12` (the copies set aside, including the old
    NuGet copy, and the run's fresh OZOLogger).
  - On the workstation, the staging copy in
    `%TEMP%\pshelly-welps-run3`.

**VMs:** both were shut down cleanly afterwards, the client first and then
the DC. They were Off before the run. The Linux lab VMs weren't touched.

**Evaluation left:**

- Client: 122,621 minutes (about 85 days).
- DC: 252,209 minutes (about 175 days).

## Findings

**No new defects.** F1 and F2 work as intended, and 13 of 13 tests passed.

**F5 (informational): whether an update leaves an `.old` file varies from
run to run.**

- I7 and I7b each left 1 `.old` file in run 2, and 0 here. In I7b the DLL
  was confirmed mapped beforehand (True) both times.
- **Inferred:** sometimes the service lets go of the old DLL during
  re-registration ("Adding provider" and "Removing provider" took about
  0.6 s), so the script's delete of the renamed file succeeds at once.
  Other times it doesn't.
- Both outcomes are handled: the delete either succeeds, or it warns and the
  next run clears the file, as run 2 showed. The tests only record the
  count, which is the right call for behaviour that varies like this.
- Nothing to change.

**Lab note (not a project finding).** The DC's DHCPServer service was
Stopped after the cold start for the third time running. This time the
client did get a 169.254.x.x address. Starting the service (event 1044) and
running `ipconfig /renew` on the client fixed it. This is recorded in
`claude/labs/ozo-ad-lab.md`.

## For the consultant

- F1 and F2 are shown working on a real machine. The test file at
  `d192c68` needs no further change from this run.
- Contesta's audit is still to come. Her run is the one to report at the
  merge.
