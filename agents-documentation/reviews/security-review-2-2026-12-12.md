# Security review 2: OZO Windows Event Log Provider Setup (2026-12-12)

Reviewer: PaulBlart. Branch `development` at `5cb8967` (Pshelly's rewrite).
This is a second pass after
[the first security review](security-review-2026-12-12.md) of this
morning, the human's decisions D6 to D9 and
[Linny's lab checks](linny-lab-checks-2026-12-12.md). Commela was editing
comments in the script at the same time, so **line numbers are those of the
committed file at `5cb8967`** (read with `git show`); function names are
given too, since her edits may shift lines.

Labels: **Verified** (observed or tested here, with evidence) ·
**Inferred** (reasoned, not tested) · **From memory** (not re-checked against
the source today).

## Summary

| ID | Severity | Location | Finding |
|---|---|---|---|
| M1 | Fixed | `Install-OZOLoggerModule`, `:908-1014` | Save, verify, move, verify, rename; PSGallery only; exactly 1.2.1; Sectigo thumbprint. Done as I intended, with one gap (N1) |
| L1 | Fixed | `Get-OZOProviderConfiguration` `:295`; `Install-OZOLoggerModule` | Installs into `%ProgramFiles%\WindowsPowerShell\Modules` |
| L2 | Fixed | `Get-OZOProgramFilesPath` `:200-211`, `Get-OZOWevtutilPath` `:213-222`, `Invoke-OZO64BitRelaunch` `:184` | All paths come from Windows APIs; tested with planted `windir` and `ProgramFiles` |
| L3 | Fixed | `Tests/Unit/File.Tests.ps1:105-146`, `KNOWLEDGE.md:77-85` | DLL and manifest SHA256 pins and a PE-shape test; I re-derived all three hashes independently |
| N1 | **Low** | `Install-OZOLoggerModule` `:977-991`; `Test-OZOModuleFile` `:834-906` | The signature check accepts any file signed by the human's certificate under any name, so a crafted "1.2.1" can carry another OZO module's code |
| N2 | Informational | `Install-OZOLoggerModule` `:962` (`Save-Module -Force`) | NuGet provider bootstrap: small residual risk, no new exposure; accept |
| N3 | Informational | `Get-OZORelaunchArgument` `:112` | `-ExecutionPolicy Bypass` on the relaunch: accept as D9 says |
| N4 | Informational | `Get-OZORelaunchArgument`, `Invoke-OZOProcess`, `Invoke-OZO64BitRelaunch` `:91-198` | Argument passing, the Sysnative path and the loop guard are sound |
| N5 | Informational | `Install-OZOProvider` `:660-776`, `Clear-OZOProviderLeftover` `:515-542`, `Uninstall-OZOProvider` | MF8's rename-aside: a standard user can't plant or race anything |
| N6 | Informational | `Set-OZOProviderChannel` `:569-623` | 20 MB and re-enabling the channel: no new risk; makes the L4 rollover harder |
| N7 | Informational | `Install-OZOLoggerModule` `:950-1013` | A killed run can leave `.save-` or `.verify-` folders that no later run removes; not loadable |
| N8 | Informational | `Install-OZOLoggerModule` `:928-933` | A newer all-users OZOLogger is trusted without a check, by design |
| N9 | Informational | whole script | The "same account, unelevated to elevated" class (L1, L2) still exists through module auto-loading; no fix recommended |

**No critical or high findings.** The fixes for M1 and L1 to L3 are what I
asked for. The one new Low (N1) is cheap to close: two hash constants and a
few lines, with no change for operators.

## Did the fixes land as intended?

### M1: fixed, with one gap (N1)

What I asked for, and what the code does at `5cb8967`:

- **PSGallery only, exact version:** `Save-Module -Name $Name
  -RequiredVersion $Version -Repository "PSGallery"` (`:962`). There's no
  `Update-Module` or `Install-Module` anywhere, and
  `Tests/Unit/File.Tests.ps1:153-156` forbids both by AST, so they can't
  creep back.
- **Saved into a private folder, then checked:** the save folder is
  `%ProgramFiles%\WindowsPowerShell\Modules\OZOLogger\.1.2.1.save-<guid>`
  (`:952`). The script checks that it holds exactly `OZOLogger\1.2.1` and
  nothing else (`:972`), then runs `Test-OZOModuleFile` against the Sectigo
  thumbprint (`:977`). It checks that the signed manifest declares 1.2.1
  (`:984-988`), moves the folder to `.1.2.1.verify-<guid>`, checks again
  (`:990-996`), and renames to `1.2.1` (`:998`). It never overwrites an
  existing version folder: an existing `1.2.1` takes the "check it, keep
  it" path (`:935-945`), and `Directory.Move` refuses an existing
  destination anyway.
- **`Test-OZOModuleFile`** is the verified-upgrade procedure's logic. It's
  default-deny by extension, rejects links and junctions, requires Valid
  plus Authenticode plus timestamp plus thumbprint, and accepts `LICENSE`
  and `PSGetModuleInfo.xml` only beside the manifest.
- **Exit codes** follow D6 and D9: Unavailable is a warning and exit 0;
  VerificationFailed and Failed exit 1 (`:1097-1103`).
- **-WhatIf** now stops before any download (`:947`, tested at
  `File.Tests.ps1:220`), which closes the security side of my I5.

**TOCTOU between verifying and copying, and staging-folder permissions.**
Both are sound, and better than I suggested. Pshelly put the save and
staging folders *inside* the all-users module folder rather than in
`%TEMP%`:

- `C:\Program Files\WindowsPowerShell\Modules` grants Users only read and
  execute. SYSTEM and Administrators get Modify on the folder and Full
  Control on what's created below it; CREATOR OWNER gets Full Control on
  what that owner creates. `OZOLogger\` inherits the same. **Verified**
  with `icacls` on this workstation. New folders the script creates there
  inherit that ACL, so only administrators, SYSTEM and TrustedInstaller can
  change files between a check and the move.
- Every step after the check is a **rename within the same folder** (same
  volume, same parent ACL). The checked bytes are the bytes that end up
  installed; nothing is copied or rewritten after the check.
- The second check in the staging folder is therefore belt and braces.
  It's harmless, so keep it.
- My I6 concern (running as SYSTEM, with `%TEMP%` under `C:\Windows\Temp`)
  no longer applies to the checked copy. PowerShellGet may still unpack in
  `%TEMP%` first, but whatever it unpacks is checked again after it lands in
  the protected folder. (Whether PowerShellGet's intermediate folder could
  be raced by a standard user is **Inferred** not to matter, for that
  reason. N1 is what would let a raced file through.)

### L1: fixed

`ModuleRoot` is `%ProgramFiles%\WindowsPowerShell\Modules`, taken from the
API (`:295`), and the module only ever lands there. Commela is changing the
README's `Install-Script` line in parallel; I haven't checked her wording.

### L2: fixed

`[Environment]::GetFolderPath(ProgramFiles)`, `[Environment]::SystemDirectory`
and `GetFolderPath(Windows)` for Sysnative. `Functions.Tests.ps1:134-141`
plants `windir` and `ProgramFiles` and asserts that the real folders are
used. **Verified** by reading.

### L3: fixed

The tests pin x86 `54050EB6...DCD2A`, x64 `175EFEFD...F1A9` and manifest
`449C69E8...C6B6`, and check the PE shape (2,560 bytes; `.rdata` and `.rsrc`
only; nothing executable; no entry point; no imports). The same hashes are
in `KNOWLEDGE.md`. **Verified independently:** I decoded the three base64
strings from the committed script myself, and their SHA256 values match the
pins and the hashes from my first review. The manifest payload is
byte-identical to the repo's `ozo-messages.man`.

## Findings

### N1 (Low): the signature check doesn't tie a file to its name or version

- **Where:** `Install-OZOLoggerModule`, `:977` (check of the saved copy) and
  `:991` (check of the staged copy); the check itself is `Test-OZOModuleFile`
  at `:869-886`. The pinned version is at `:293`, the thumbprint at `:294`.
- **Weakness:** CWE-345 (Insufficient Verification of Data Authenticity);
  in effect CWE-494 for the file contents.
- **What the check proves:** each code file was signed by the human's
  Sectigo certificate. It doesn't prove the file is *OZOLogger 1.2.1's*
  `OZOLogger.psm1`. An Authenticode signature on a PowerShell file doesn't
  cover its file name. **Verified:** a scratch copy of OZOStrings 1.2.1's
  `OZOStrings.psm1`, renamed to `OZOLogger.psm1`, reports `Valid`, the
  thumbprint `19427FB7...529D` and a timestamp, which is exactly what
  `Test-OZOModuleFile` accepts. On this workstation alone, 20 installed
  `.psd1` and `.psm1` files carry that signature (OZO, OZOAD, OZOFiles,
  OZOLogger, OZORegistry, OZOStrings, and several versions of some), and
  every one is public on the Gallery.
- **Attack path:** someone who controls what `Save-Module` receives serves
  a package called OZOLogger 1.2.1. It holds the genuine signed
  `OZOLogger.psd1` (so the version check at `:984` passes) and a different
  Sectigo-signed file as `OZOLogger.psm1`: another OZO module, or an
  OZOLogger release with a bug the pin was meant to avoid. Every check
  passes, and the file goes into Program Files as OZOLogger 1.2.1. Ways to
  control the feed:
  1. a compromise on the Gallery's side, or of the human's Gallery account;
  2. TLS interception with a trusted certificate;
  3. the elevated administrator's own unelevated processes editing
     `%LOCALAPPDATA%\Microsoft\Windows\PowerShell\PowerShellGet\PSRepositories.xml`
     so that the name `PSGallery` points to another feed. This is the same
     UAC class as L1 and L2. **Inferred:** the file exists on this
     workstation, but I didn't test whether PowerShellGet accepts an edited
     `PSGallery` entry.
- **Impact:** limited. Only code the human signed can run, so there's no
  arbitrary attacker code. What's realistic is breaking every OZO script on
  the machine (the logging functions are missing), or a downgrade to a
  known-buggy OZOLogger. Both would run in SYSTEM scheduled tasks.
- **Why Low:** it needs control of the feed, and the payload is the human's
  own code. It's still worth closing, because the cost is near zero and the
  version is already pinned exactly. A pin bump already needs a release of
  this script (D6), so a hash bump comes free with it.
- **Fix direction (Pshelly):** record the SHA256 of each code file of
  OZOLogger 1.2.1 in the configuration, next to `ModuleVersion`. After
  `Test-OZOModuleFile` passes, require each code file's hash to match as
  well: signature **and** hash, not either. (The existing `PinnedFile`
  parameter accepts a file on hash *instead of* a signature, so it's the
  wrong tool here. Leave it alone, since it matches the shared procedure.)
  Apply this in both checks and on the "already installed" path (`:937`).
  The Gallery hashes, **Verified** today with `Save-Module` into an empty
  scratch folder (deleted afterwards), and identical to this workstation's
  installed copy:
  - `OZOLogger.psd1` `EB0C138DE76D648D25A1AACAEB1E4521E7EDC2D28D4BFBB5B7C3D5E5941CA057`
  - `OZOLogger.psm1` `3EA724C7CE3CE770C74A2AF18B56BD3F85194AA46B7998A918A0CF1895A72B79`
  - `LICENSE` `189B1AF95D661151E054CEA10C91B3D754E4DE4D3FECFB074C1FB29476F7167B`
    (optional; it's data)
  - Don't pin `PSGetModuleInfo.xml`: PowerShellGet writes it locally and it
    differs on every save.
  Keep the signature check too, so a mistyped hash can't let an unsigned
  file in.
- **Test (fails on `5cb8967`, passes on the fix):** a fake save whose
  `OZOLogger.psm1` reports a Valid, timestamped Sectigo signature but has
  different bytes from the pinned hash leads to `VerificationFailed`, no
  `1.2.1` folder, and exit 1. A second case covers the "already installed"
  path.
- **Doc (Commela):** a line in `KNOWLEDGE.md` saying that raising the
  OZOLogger pin means updating the version and the file hashes together.

### N2 (Informational): `Save-Module -Force` and the NuGet provider bootstrap

- **When it happens:** only when PackageManagement has no NuGet provider of
  at least 2.8.5.201. In practice that's a clean Windows PowerShell 5.1
  machine with only the in-box PowerShellGet 1.0.0.1 and PackageManagement
  1.0.0.1. PackageManagement 1.4.8.1 (which comes with PowerShellGet 2.2.5)
  ships `Microsoft.PackageManagement.NuGetProvider.dll` built in, so it
  never bootstraps. **Verified** by listing the module folders here.
- **What `-Force` does:** in PowerShellGet 1.0.0.1, `Install-NuGetClientBinaries`
  skips the `ShouldContinue` prompt when `-Force` is set, then calls
  `Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope
  AllUsers -Force` (AllUsers because the session is elevated).
  **Verified** by reading `PSModule.psm1:7455-7471`. The provider DLL goes
  to `%ProgramFiles%\PackageManagement\ProviderAssemblies\nuget\<version>`
  and is loaded into this elevated process at once. Without `-Force`, the
  prompt would only ask the operator "install NuGet?"; it shows no
  integrity information the operator could judge. So `-Force` removes a
  click, not a check.
- **Integrity of the bootstrap:** the provider comes from a Microsoft
  `go.microsoft.com/fwlink` feed over HTTPS (both fwlink IDs appear in
  PackageManagement 1.0.0.1's `CoreProviders.dll`; **Verified**).
  PackageManagement 1.0.0.1's main DLL contains `IsSignedAndTrusted` and
  `WinVerifyTrust`, which points to an Authenticode check on downloaded
  providers. **Inferred:** I couldn't confirm from source or documentation
  today whether it insists on a Microsoft signer or accepts any trusted one.
  The provider installed on this workstation is Valid and signed by
  Microsoft Corporation (**Verified**).
- **Residual risk:** an attacker would need to subvert Microsoft's bootstrap
  feed or CDN, or intercept TLS with a trusted certificate, at the moment a
  clean machine runs this script. The gain would be code running as
  administrator or SYSTEM. The likelihood is very low, and it isn't new
  exposure: an administrator's first `Install-Module` on that machine does
  the same download.
- **Options:**
  1. **Accept (recommended).** No code change. Optionally, Commela adds a
     sentence to `KNOWLEDGE.md` saying that on a clean 5.1 machine the
     script may install Microsoft's NuGet provider for all users.
  2. Refuse when the provider is missing and tell the operator to install
     it. This adds friction on every new machine, for a risk the operator
     takes on anyway when they follow the instruction. Not recommended.
  3. Skip PowerShellGet: download the `.nupkg` from the Gallery's v2
     package URL with `Invoke-WebRequest`, unzip it, remove the NuGet
     metadata files, then run the same checks. That removes the bootstrap,
     and with it PowerShellGet's own code and `PSRepositories.xml` from the
     chain of trust. It's about 30 lines of new code to maintain. Worth it
     only if the team wants the strictest chain. With N1's hash pin in
     place, what gets installed is already fixed to exact bytes whatever
     the feed sends, so the remaining gain is small.

### N3 (Informational): the relaunch uses `-ExecutionPolicy Bypass` (D9)

- **Where:** `Get-OZORelaunchArgument`, `:112`.
- **What it changes:** execution policy isn't a security boundary
  (Microsoft's `about_Execution_Policies`; **From memory**). Still, here's
  exactly what Bypass changes:
  - A policy set by **Group Policy** (MachinePolicy or UserPolicy) overrides
    a command-line `-ExecutionPolicy` (**From memory**). So in managed
    estates, where policy is actually used as a control, Bypass changes
    nothing.
  - A **process-scope** policy is carried in the environment variable
    `PSExecutionPolicyPreference` and is inherited by the child
    (**Verified**: a child started with `-ExecutionPolicy Bypass` reports
    `PSExecutionPolicyPreference=Bypass`). Without the switch, the child
    would inherit the operator's own command-line choice.
  - The **LocalMachine** policy is stored under `HKLM\SOFTWARE`, which
    WOW64 redirects, so 32-bit and 64-bit PowerShell can have different
    LocalMachine policies (**From memory**). This is the real reason for
    the switch: without it, a 64-bit host left at the client default
    `Restricted` would refuse a relaunch that the 32-bit host allowed.
- **The one weakening:** under a non-GPO `AllSigned` or `RemoteSigned`, the
  parent checked the file's signature and the child doesn't. If someone
  swaps the file during the second or so between the two, the child runs the
  swapped file. That needs write access to the script's folder. For
  `Install-Script -Scope AllUsers` (Program Files) that means an
  administrator. For a copy in the operator's Downloads, it means code
  already running as the operator (the UAC class of L1).
- **Alternative considered:** pass the parent's effective policy
  (`Get-ExecutionPolicy`) instead of Bypass. That keeps the parent's
  decision and still fixes the 32/64-bit split. But under `AllSigned` with a
  publisher not in Trusted Publishers, an operator who answered "Run once"
  would be asked again, and a `-NonInteractive` run would fail. That's real
  friction for a "possible but unlikely" race. **Not recommended.**
- **Conclusion:** I confirm D9. Keep Bypass. The README's
  `-Scope AllUsers` (L1, Commela) is the proportionate cover, because it puts
  the file where only administrators can swap it.

### N4 (Informational): argument passing, Sysnative and the loop guard are sound

- **Arguments:** only five fixed switch names are passed on, and only when
  true (`:120-125`), plus `-NonInteractive` when the parent had it. The only
  free text is `$PSCommandPath`, wrapped in double quotes (`:118`). A
  Windows file name can't contain `"`, and a file path can't end in `\`, so
  it can't break out of the quotes. `-File` arguments aren't parsed as
  PowerShell, so `$`, `'` and `;` in a path are inert. No injection.
- **Process start:** `ProcessStartInfo` with an absolute `FilePath` and
  `UseShellExecute = $false` (`:145-147`). `CreateProcess` is given a full
  path, so there's no search-path lookup, no shell and no file-association
  handling. `-NoProfile` keeps the operator's profile out of the elevated
  child, which is a small improvement over a plain relaunch.
- **Sysnative:** built from `GetFolderPath(Windows)` (`:184`), not from
  `%windir%`, and used only when `Test-OZOWow64Process` is true, the one
  case in which Sysnative exists. It's a WOW64 alias to System32, which
  standard users can't write to.
- **Loop guard:** `OZO_WEL_RELAUNCHED` is process-scoped, inherited by the
  child, and removed in `Finally` (`:186-195`; tested at
  `Script.Tests.ps1:510, 531-546`). If a caller pre-sets it, the 32-bit run
  refuses with exit 1. That's denial of service by someone who already
  controls the caller's environment, so it's not a concern. The child keeps
  the variable and passes it to `wevtutil`, which is harmless.
- **Exit code:** passed through as an integer, so 0, 1 and 3010 survive.

### N5 (Informational): MF8's rename-aside update and rollback

- **Can a standard user plant `.new-<id>` or `.old-<id>` files, or race the
  swap?** No. The provider folder is under
  `%ProgramFiles%\One Zero One\` and inherits the Program Files ACL. I
  **Verified** that in the first review (I1). It's created by
  `New-OZOFolder` with inherited permissions. The `<id>` is a fresh random
  GUID per run (`:688`). Each staged file is read back and compared before
  the swap (`:700`). The swap and rollback are renames within that folder.
  Only an administrator could interfere, and an administrator doesn't need
  to.
- **Leftover cleanup** (`Clear-OZOProviderLeftover`, `:531`) deletes only
  files matching `^ozo-messages\.(dll|man)\.(new|old)-[0-9a-f]{32}$`, with
  `-File`, so it can't be steered into deleting a folder. A symbolic-link
  file that matched would be unlinked, not followed.
- **Rollback:** each failure point either leaves the registered provider
  untouched or re-registers the old manifest (`:736-761`). A failed rollback
  logs an Error and exits 1, so nothing fails silently. That closes my I2.
- **`-Remove`** deletes the provider folder with `Remove-Item -Recurse
  -Force`. Windows PowerShell 5.1 has a history of following directory
  links during recursive deletes (**From memory**). Planting a junction in
  that folder needs administrator rights, though, so it's not a finding.

### N6 (Informational): the 20 MB channel size and re-enabling the channel

- `wevtutil sl <channel> /e:true /ms:<n>`: `<n>` is the largest of a
  constant, the size `Get-WinEvent -ListLog` reports now, and the size it
  reported before `um`. It's always an integer, and the arguments are passed
  as an array to an absolute path. No injection. Changing channel settings
  needs administrator rights, so a standard user can't inflate the size to
  fill the disk.
- Security effect: positive. Rolling the log over (my L4) now takes about
  20 times as much junk, and re-enabling a disabled channel restores
  visibility. L4 stays accepted as D6 records.
- Whether `wevtutil` takes `/e:true` and `/ms:` together is a functional
  question for integration tests I2, I6 and I7, not a security one.

### N7 (Informational): no cleanup of stale OZOLogger temporary folders

- **Where:** `Install-OZOLoggerModule`, `:950-953` and the `Finally` at
  `:1004-1013`.
- If the process is killed (closed console, deployment-tool timeout) while
  downloading, `Finally` doesn't run, and `OZOLogger\.1.2.1.save-<guid>` or
  `.verify-<guid>` stays in Program Files. Later runs never remove it,
  unlike the provider's `.new` and `.old` files. It isn't loadable as
  OZOLogger: the folder names don't parse as versions (**Inferred**), and
  only administrators can write there.
- **Fix (optional, Pshelly):** at the start of `Install-OZOLoggerModule`,
  delete `OZOLogger\.*.save-*` and `.*.verify-*` folders, mirroring
  `Clear-OZOProviderLeftover`. This is tidiness, not security.

### N8 (Informational): a newer all-users OZOLogger isn't checked

- **Where:** `:928-933`. If any version newer than 1.2.1 is installed for
  all users, the script returns `Current` without checking its signatures.
  That follows the first review ("no downgrade, no download"), and only an
  administrator can install there. Docs should say "makes sure OZOLogger
  1.2.1 or newer is present; checks the signatures of what it installs",
  not that every OZOLogger on the machine is checked. Commela may want to
  check the wording.

### N9 (Informational): the UAC class remains through module auto-loading

When an administrator runs the script elevated, PowerShell auto-loads
PowerShellGet and PackageManagement for `Save-Module`. It looks in the
administrator's per-user module folder first, and `PSModulePath` itself can
be extended from `HKCU\Environment`. So code already running unelevated as
that administrator could get a module of its own loaded into the elevated
run. This is the precondition of L1 and L2. UAC isn't a security boundary
(**From memory**, Microsoft's servicing criteria), and no in-script fix is
proportionate. It doesn't apply when the script runs as SYSTEM from a
deployment tool, because SYSTEM's profile is administrator-only. The
per-user OZOLogger shadowing note Commela is writing covers the user-visible
part. No action.

## What I ran, read and couldn't check

- **Read in full:** `ozo-windows-event-log-provider-setup.ps1` at `5cb8967`
  (base64 lines skipped), `agents-documentation/STATUS.md`, `DECISIONS.md`
  D6 to D9, my first review. **Sampled:** `Tests/Unit/*.Tests.ps1` and
  `Tests/Support/OZOTestSupport.ps1` (security assertions only),
  `KNOWLEDGE.md:45-85`, PowerShellGet 1.0.0.1's `Install-NuGetClientBinaries`.
  **Not read:** Linny's lab-check file in full (its conclusions are in D7);
  `Tests/Repro/`; the integration suite.
- **Ran (all read-only or in scratch folders, since deleted):** decoded and
  hashed the three payloads from the committed script; `icacls` on
  `%ProgramFiles%\WindowsPowerShell\Modules` and `...\OZOLogger`; a
  `PSExecutionPolicyPreference` inheritance check; listed PowerShellGet,
  PackageManagement and package providers; `Get-AuthenticodeSignature` on the
  installed NuGet provider and on the installed OZO modules; a rename test
  of a signed module file; `Save-Module` of OZOLogger 1.2.1 into an empty
  scratch folder, with hashes; string searches of the PackageManagement
  DLLs.
- **Not done, deliberately:** registering or removing the provider; running
  the script; installing anything; the `PSRepositories.xml` redirection
  test (N1 route 3); a NuGet bootstrap on a clean machine. These belong on
  the lab client VM if the human wants proof.
- **Not settled:** whether PackageManagement 1.0.0.1's bootstrap requires a
  Microsoft signature or just any trusted one (N2). A web search found no
  documentation; the OneGet source would answer it.
- **Not available:** gitleaks, Semgrep. There's no dependency manifest to
  scan. No CVE applies, and I cite none.

## Decisions for the human

1. **N1:** add the OZOLogger file-hash pin next to the version pin
   (recommended: no operator friction, closes the substitution route), or
   accept that the signature check alone binds the files.
2. **N2:** accept the NuGet bootstrap residual (recommended), or ask for
   option 3 (download the `.nupkg` directly, no PowerShellGet).

Neither is critical or high, so neither blocks release. D9's
`-ExecutionPolicy Bypass` is confirmed (N3).

## For Pshelly

N1 (hash pin plus a test that fails on `5cb8967`); optionally N7 (clean up
stale `.save-` and `.verify-` folders, mirroring `Clear-OZOProviderLeftover`).

## For Commela

`KNOWLEDGE.md`: raising the OZOLogger pin means updating the version and the
file hashes together (N1); optionally, a clean 5.1 machine may get
Microsoft's NuGet provider installed for all users (N2). Docs wording for N8
("1.2.1 or newer").

## For Contesta

When she audits: check that the N1 test really uses a Valid, correctly
thumbprinted signature on wrong bytes. A test that only flips the
thumbprint would pass on the old code too.
