# Event log checks for the M2 fixes (Linny, 2026-12-12)

Answers to the "For Linny" questions in `m2-code-review-2026-12-12.md`
(MF8, SF4, C6, C7) and PaulBlart's L4 in `security-review-2026-12-12.md`,
for Pshelly's rewrite under D6.

Labels: **Verified** (observed today, with where), **Inferred** (follows
from something verified or from the documentation), **Hypothesis** (likely,
not shown).

## What was and wasn't run

- **The AD lab client VM was off** (and so was the DC) when this started.
  The brief said not to start anything in that case, so **nothing was run
  on the lab** and nothing was registered or removed anywhere. The two
  checks that need an elevated, disposable machine are listed under
  "Still to run on the lab" with exact steps.
- **On the workstation** (Windows 11 Pro 10.0.26300, x64, unelevated), all
  read-only:
  - Read the existing "One Zero One" registration: the registry keys,
    `wevtutil gl`, the files and the log's history.
  - Ran a file-locking test on **temporary copies** of `ozo-messages.dll`
    in `%TEMP%`. A child process loaded each copy with `LoadLibraryExW`,
    using the data-file and image-resource flags and as a plain image.
  - Checked which processes map the DLL when the log is read and
    formatted.
  - Loaded the script's embedded x86 and x64 DLLs into 32-bit and 64-bit
    processes.
  - The temporary folder was deleted afterwards. **Verified**.
- Documentation: Microsoft Learn pages listed under "Sources".

## 1. Is ozo-messages.dll locked so an update can't overwrite it?

**Short answer:** whatever process maps the DLL, overwriting it in place
fails until that process lets go. Renaming it aside always works. In the
lab, whether the Event Log service holds it is still to confirm, but it is
likely. Design the update so it never needs to overwrite the DLL in place.

### What I tested (Verified, workstation, temp copies)

A child process held a copy loaded with each `LoadLibraryExW` mode, and a
second process then tried five things:

| Load mode (flags) | Open for write | `WriteAllBytes` (truncate) | Rename aside | New file at the old name | Delete the renamed file |
|---|---|---|---|---|---|
| `AS_DATAFILE` (0x2) | ok | **fails**: "cannot be performed on a file with a user-mapped section open" | ok | ok | ok |
| `AS_IMAGE_RESOURCE` (0x20) | fails, in use | **fails**, in use | ok | ok | denied until released |
| 0x20 + 0x2 (0x22) | fails, in use | **fails**, in use | ok | ok | denied until released |
| `AS_DATAFILE_EXCLUSIVE` (0x40) | fails, in use | **fails**, in use | ok | ok | ok |
| plain image (0x0) | fails, in use | **fails**, in use | ok | ok | denied until released |

So `[System.IO.File]::WriteAllBytes` over a mapped DLL fails in **every**
load mode, and renaming the old file then writing the new one succeeds in
every mode. Opening with `FileAccess.Read`, `FileShare.Read` succeeded in
every mode. A read-only open therefore can't detect a mapping, and neither
can an open with `FileShare.None`, because a section isn't a handle
(**Inferred** from the 0x2 row: the open succeeded and only the truncate
failed).

### Who maps it in normal use

- **Verified (workstation):** in a fresh 64-bit pwsh 7 process and a
  64-bit Windows PowerShell 5.1 process, `Get-WinEvent -LogName "One Zero
  One/Operational"` read and **formatted** an event (`.Message` rendered
  "ozo-lab-customize-isos.ps1:Process complete."). Afterwards
  `ozo-messages.dll` was **not** mapped in the reading process. A positive
  control found `kernelbase.dll` in the same scan, so the scan works.
- **Inferred:** the message was formatted outside the reader, so it
  happened in the Event Log service, which loads the provider's
  resource/message file. Event Viewer (`mmc.exe`) uses the same
  `wevtapi` calls, so it most likely doesn't map the DLL itself either.
- **Hypothesis, to confirm on the lab (needs elevation):** the Event Log
  service (`svchost.exe -k LocalServiceNetworkRestricted`, service
  `EventLog`) keeps the DLL mapped while it caches the publisher's
  metadata. This happens after any event has been formatted, and probably
  also after `wevtutil im`. If so, MF8's "unregistered, then the write
  fails" is the **normal** case for an update on a machine that has used
  the log, not a rare one. Treat it as likely.

### What this means for MF8 (for Pshelly)

- **The pre-check proposed in MF8 isn't reliable.** Opening the DLL with
  `FileShare.None` doesn't detect a data-file mapping (the 0x2 row).
- **What works in every mode is rename, not overwrite (Verified):**
  1. Write the new DLL and manifest as `ozo-messages.dll.new` and
     `ozo-messages.man.new`. Nothing is unregistered yet, so a failure
     here leaves the old provider intact.
  2. Rename the installed files to `.old`, then `.new` to the final names.
     If a rename fails, put back what was moved and stop.
  3. `wevtutil um` with the **old** manifest (`.old`), then `wevtutil im`
     with the new one, then `sl /e:true`. Check each exit code.
  4. If `im` fails, re-register the old one (`im` the `.old` manifest after
     renaming the `.old` files back) and exit 1.
  5. Try to delete the `.old` files. If the service still maps the old DLL
     the delete is refused (0x20 and 0x0 rows): that's a Warning. Clear
     any `.old` left over at the start of the next run.
- This leaves `im` as the only step between `um` and a working
  registration.
- Test it in T11's style: hold the installed DLL with
  `LoadLibraryExW(path, 0, 0x22)` in another process during the update.
  That is a faithful stand-in for the service's mapping, whereas T11's
  read handle isn't: a read handle doesn't block a rename, and a mapping
  doesn't block a `FileShare.None` open.

## 2. What remains after `wevtutil um`, and what a clean `-Remove` needs

### What a registration creates (Verified, workstation, read-only)

- `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Publishers\{1A87849A-29DF-464E-8AE9-71D981A0667C}`
  - Values: `(default)` "One Zero One", `ResourceFileName` and
    `MessageFileName` (expanded to
    `C:\Program Files\One Zero One\OZO-Windows-Event-Log-Provider\ozo-messages.dll`),
    and `Enabled` 1.
  - Subkey `ChannelReferences` (`Count` 1), with `ChannelReferences\0`
    holding "One Zero One/Operational", `Id` 16 and `Flags` 0.
- `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Channels\One Zero One/Operational`
  - Values: `OwningPublisher`, `Enabled`, `Isolation` 0, `ChannelAccess`
    and `Type` 1.
  - No `MaxSize` or `Retention` value, so the defaults apply.
- The log file: `%SystemRoot%\System32\winevt\Logs\One Zero One%4Operational.evtx`.
- No legacy `HKLM\SYSTEM\CurrentControlSet\Services\EventLog\One Zero One`
  key. Unelevated, I could check that exact path but couldn't enumerate
  every subkey of `EventLog` (access denied on some), so "no legacy source
  anywhere" is **Inferred**. The script never creates one, so none is
  expected.
- The install folder holds only `ozo-messages.dll` (2560 bytes) and
  `ozo-messages.man`.

### After `um` (not run; the lab was off)

- **Inferred** from the wevtutil documentation ("Uninstalls all publishers
  and logs from a manifest"): both the `Publishers\{GUID}` key (with
  `ChannelReferences`) and the `Channels\One Zero One/Operational` key are
  removed. That includes any size or retention an administrator set on
  the channel.
- **Hypothesis:** the `.evtx` file is **not** deleted. Its history survives
  the removal, and a reinstall picks the old events up again.

### Recommendation for `-Remove` (D6)

- `um`, then delete the DLL, the manifest and the provider's folder (D6),
  then delete `%ProgramFiles%\One Zero One` **only if it is empty**. That
  folder is the human's shared vendor folder.
- Deleting the DLL right after `um` may be refused while the service
  still maps it (Verified that a mapped DLL can't be deleted in the
  image-resource and image modes). Make that a Warning that names the
  file, as SF4 proposes. Optionally rename it to `.old` first, so that a
  reinstall isn't blocked by it.
- **Leave the `.evtx` alone** and say so in GUIDE.md: it's the operator's
  log history, and deleting it is destructive. If the human wants a
  "purge" option, run `wevtutil cl` **before** `um`, behind a separate
  switch. Clearing needs the channel to exist, and deleting the file
  afterwards would race the service.
- Nothing else is needed. Don't touch the `WINEVT` keys directly: `um`
  owns them. If they survive `um` on the lab, that's a finding to report,
  not something to clean by hand.

## 3. Re-enabling the channel, and size and retention

### Re-enable on the "already current" path: yes

- The manifest declares `enabled="false"` (the schema's default too,
  **Verified** in the ChannelType documentation). The script turns the
  channel on with `wevtutil sl /e:true` after `im`.
- **Hypothesis:** writing to a disabled channel doesn't raise an error.
  The event is quietly dropped, so `Write-OZOProvider`'s and OZOLogger's
  fallback never fires and the messages vanish. That's worse than a
  missing provider.
- Recommendation: on every run, read `wevtutil gl` (or `Get-WinEvent
  -ListLog`). If `IsEnabled` is false, run `sl /e:true` and log a
  **Warning** ("The One Zero One/Operational log was disabled; enabled
  it.").
- It's idempotent, costs one call, and matches what the script is for. It
  does override an administrator who disabled the channel on purpose. I
  think that's the right default for a setup script, but it changes what
  the script does on an existing install, so it's the **human's call**.

### Size: 1 MB is too small; recommend 20 MB, circular

- **Verified (workstation):** `maxSize` 1052672, `retention` false
  (circular). The file is already **at its cap** (`FileSize` = 1052672)
  after 1,387 events from 2026-09-15 to 2026-12-10: about 760 bytes per
  event, about 3 months. The oldest event is still the install itself, so
  it is just about to start overwriting.
- On a server running scheduled OZO tasks, 1 MB could hold only days.
  **Inferred** from the measured rate.
- 1 MB is the schema's default **and minimum** (`ChannelLoggingType`:
  "The default (and minimum) value is 1 MB"), not a deliberate choice.
- **Recommend 20 MB** (20971520 bytes, a multiple of 64 KB as wevtutil
  needs):
  - About 27,000 events, or about 4.5 years at the workstation's rate
    (**Inferred**).
  - Negligible disk.
  - The same order as Windows' own Application log (**Inferred** from
    memory, not checked today).
  - It also makes PaulBlart's L4 rollover by junk events about 20 times
    harder. That's not a control, just friction.
- **Keep retention false (circular).** With `retention` true, wevtutil's
  documentation says "existing events are retained, and incoming events
  are discarded": OZO scripts would silently stop logging when it fills.
  Keep `autoBackup` off (it needs retention true, and it fills the disk
  with archives).

### How to set it, and what it does to existing installs

There are two ways to set it:

- **(a)** add `<logging><maxSize>20971520</maxSize></logging>` to the
  channel in the manifest;
- **(b)** run `wevtutil sl "One Zero One/Operational" /ms:20971520` after
  `im`.

I recommend **(b)**:

- It doesn't change the manifest, so it doesn't change the DLL pairing
  that `MANIFEST.md` records. **Hypothesis:** with (a), the DLL would need
  recompiling with `ozo-messages-compile.cmd` to match.
- It lets the script respect an administrator's choice.

Rules for (b):

- **Never shrink.** Set `/ms` only when the current `maxSize` is below
  20 MB. That leaves an administrator's larger size alone. Shrinking an
  existing log also needs it cleared first (**Inferred**).
- **Carry the size across an update.** Since `um` deletes the channel
  configuration (**Inferred**), read the current `maxSize` before `um`,
  and after `im` set `max(previous, 20 MB)`. Otherwise every update quietly
  resets a tuned log to 1 MB, which is true of the current script already.

**Effect on existing installs:**

- **New installs and updates:** they get 20 MB.
- **Machines that are already current:** they change only if the human
  also wants the size applied on the "already current" path, like the
  re-enable above. I'd do both there: it's growth only and loses no
  events.
- It's an operator-visible change, so it's the **human's call**.

## 4. Does the bitness of a resource-only message DLL matter?

**Short answer:** not for how message files are used. Bitness only matters
if a process loads the DLL as executable code.

- **Verified (workstation):** both of the script's embedded DLLs (x86 and
  x64) loaded into **both** a 32-bit and a 64-bit Windows PowerShell
  process with `LOAD_LIBRARY_AS_DATAFILE`, `AS_IMAGE_RESOURCE` and both
  together. `FindResourceW(..., 1, "WEVT_TEMPLATE")` found the 882-byte
  template every time.
- The only failure was loading the **x64** DLL as a plain executable image
  (flags 0) into a **32-bit** process: error 193, "not a valid Win32
  application". The x86 DLL loaded even as a plain image into a 64-bit
  process.
- **Verified (workstation):** a 32-bit Windows PowerShell process on
  64-bit Windows read and formatted a One Zero One event from the
  installed **x64** DLL. That's the "32-bit process reading the log"
  case: it works.
- Microsoft's LoadLibraryEx page says the data-file and image-resource
  flags are for loading "a DLL only to extract messages or resources from
  it". It doesn't discuss bitness at all, so "bitness doesn't matter for
  resource loading" rests on today's test, not on a documented guarantee.
  **Verified** for these DLLs on this build. **Inferred** in general.
- **32-bit Windows on an x64 processor:** `CIM_Processor.Architecture` is
  9, so the script installs the x64 DLL. That OS can only read it through
  the data and resource paths, which worked from a 32-bit process above.
  It's **Inferred** to work. It's not tested, and 32-bit Windows 10 is the
  last 32-bit client release, so it's a shrinking case.
- **Consequence for C7:** choosing by OS bitness
  (`[Environment]::Is64BitOperatingSystem`) is tidier than by CPU, but
  getting it "wrong" doesn't break anything. The x86 DLL works in every
  case tested. Whether to keep two DLLs, or to drop the CPU check that
  rejects ARM64, is a behaviour change for the human. Note that the
  resource-only DLL would very likely load on ARM64 too, but that's a
  **Hypothesis**, not tested.

### A related risk (Hypothesis)

- In a **32-bit PowerShell process on 64-bit Windows**:
  - `$Env:ProgramFiles` is `C:\Program Files (x86)`, so the script writes
    the DLL there.
  - `$Env:windir\System32\wevtutil.exe` is redirected to SysWOW64's copy.
  - The manifest's `%PROGRAMFILES%` may expand to a different folder than
    the one the script wrote to, depending on which process expands it.
- That could register a message file that doesn't exist. Messages would
  then show "the description for Event ID ... cannot be found".
- This belongs with PaulBlart's L2 (API-derived paths): either refuse to
  run in a 32-bit process on a 64-bit OS
  (`[Environment]::Is64BitOperatingSystem -and -not
  [Environment]::Is64BitProcess`), or use `$Env:ProgramW6432` and
  `Sysnative`. Worth one test on the lab.

## Still to run on the lab (when the client VM is available)

All elevated, on `OZO AD Lab Windows Client` only, with the repo's `main`
copy of the script copied to `C:\Work\OZO-WELPS\<label>`:

1. **Install:** `-File ozo-windows-event-log-provider-setup.ps1`.
   - Record the `Publishers\{GUID}` and `Channels\...` keys and
     `wevtutil gl`.
2. **Lock test:** write and read events with `New-WinEvent`, then
   `Get-WinEvent ... | % Message`.
   - Then, without anything else open, try
     `[IO.File]::WriteAllBytes($dll, [IO.File]::ReadAllBytes($dll))` and a
     rename to `.old` and back.
   - Repeat with Event Viewer open on the log: start `eventvwr.msc` in a
     console session through autologon (see `ozo-ad-lab.md`), because
     PowerShell Direct has no desktop.
   - Repeat after `Restart-Service EventLog -Force`, before any read.
   - Use Sysinternals `handle.exe -a ozo-messages` or `listdlls`, if the
     human allows the download, to name the holder. Otherwise list the
     modules of the EventLog service's `svchost` process via `tasklist /m`.
3. **Disabled channel:** run `wevtutil sl ... /e:false`, write with
   `New-WinEvent`, and record whether it errors and whether the event
   appears after re-enabling.
4. **Remove:** run with `-Remove`. Record whether both registry keys are
   gone, whether the `.evtx` stays, and whether the files and folder stay
   (they do with the current script, per T5).
   - Then delete the folder by hand, so the VM is left as found.
   - If `um` leaves keys behind, record them before removing them.

## Sources

- LoadLibraryExW, data-file and image-resource flags:
  https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryexw
- ChannelType (`enabled` defaults to false; `logging` child):
  https://learn.microsoft.com/en-us/windows/win32/wes/eventmanifestschema-channeltype-complextype
- ChannelLoggingType (`maxSize` default and minimum 1 MB, `retention`,
  `autoBackup`):
  https://learn.microsoft.com/en-us/windows/win32/wes/eventmanifestschema-channelloggingtype-complextype
- wevtutil (`um`, `sl /ms`, `/rt`):
  https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/wevtutil
