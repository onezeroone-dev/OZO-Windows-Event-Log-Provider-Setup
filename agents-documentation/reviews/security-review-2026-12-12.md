# Security review: OZO Windows Event Log Provider Setup (2026-12-12)

Reviewer: PaulBlart. Branch `development` at `11d48c8` (plus uncommitted
documentation changes in `agents-documentation/`; the script itself is
unchanged since `45cb85c`, v1.0.1). Scope as briefed by the consultant: the
script, its embedded message DLLs and manifest, the run-time OZOLogger
install, file permissions, `wevtutil`, the fallback logger, Gallery signing
and `SECURITY.md`. Pshelly's functional review runs in parallel
(`m2-code-review-2026-12-12.md`); where a bug of hers has a security side, I
cross-reference it rather than repeat it.

Labels: **Verified** (observed or tested here, with evidence) ·
**Inferred** (reasoned, not tested) · **From memory** (not re-checked against
the source today).

## Summary

| ID | Severity | Location | Finding |
|---|---|---|---|
| M1 | Medium | `ozo-windows-event-log-provider-setup.ps1:219-245` | OZOLogger is installed and updated as administrator with no repository, version, scope or signer check |
| L1 | Low | `:232`, `README.md:12` | Default install scope is the admin's own Documents folder, which unelevated code can change and elevated runs then load |
| L2 | Low | `:67`, `:70` | `wevtutil.exe` and the install folder are located through environment variables |
| L3 | Low | `:271-272`, `MANIFEST.md`, `ozo-messages-compile.cmd` | Embedded DLLs have no recorded hash or test; provenance checked today and good |
| L4 | Low | embedded manifest `:286`; channel ACL | Any interactive user can write (forge) and roll over the One Zero One log |
| L5 | Low | repository | No `SECURITY.md`; secret scanning and push protection are off |
| I1-I7 | Informational | various | Permissions are sound, `wevtutil` use is safe, the fallback logger, signing, and cross-references to Pshelly's bugs |

**No critical or high findings.** Nothing here is exploitable by a
standard user against a correctly installed machine today. The most
important item is M1, because it is where one compromise (of the Gallery
account or the Gallery) would become code running as administrator or
SYSTEM on every machine that runs this script, and because fixing Pshelly's
`Get-Module` bug turns it from a rarely reached path into one that runs on
every invocation.

## Threat model (short)

- **What's worth protecting:** the machines this runs on. It runs elevated,
  writes into Program Files, registers a machine-wide event provider and
  installs OZOLogger, which every OZO script imports, including scheduled
  tasks running as SYSTEM (OZOTaskScheduler). Secondarily, the integrity of
  the One Zero One event log as a record of what OZO scripts did.
- **Who might attack it:**
  1. Someone who gains publishing rights to OZOLogger on the PowerShell
     Gallery (stolen API key, account takeover, Gallery compromise).
  2. A standard local user, or malware running unelevated, on a machine
     where an administrator later runs this script or an OZO script.
  3. Someone who gets a change into the repo (today only the human
     commits; a future contributor PR is the realistic route).
- **Entry points:** the Gallery package of this script; the Gallery
  package of OZOLogger fetched at run time; files and folders the script
  writes and reads; environment variables of the elevated process; the
  event channel.

## Findings

### M1 (Medium): OZOLogger is installed as administrator with no repository, version, scope or signer check

- **Where:** `ozo-windows-event-log-provider-setup.ps1:219-245`
  (`InstallModules`), with the module list at `:61`. `Update-Module -Name
  $module` at `:225`, `Install-Module -Name $module` at `:232`.
- **Weakness:** CWE-494 (Download of Code Without Integrity Check),
  CWE-829 (Inclusion of Functionality from Untrusted Control Sphere).
- **What happens today:** the install path is almost never reached, because
  `Get-Module` without `-ListAvailable` (`:222`) only sees an imported
  module (Pshelly's must-fix). When it is reached, `Update-Module` pulls
  whatever OZOLogger version is newest, from whichever registered
  repository has it, and the catch falls back to `Install-Module` with the
  same lack of constraints. Nothing checks who signed what arrived.
- **Attack path:** whoever can publish an "OZOLogger" package that this
  call will pick (a stolen Gallery API key, a Gallery-side compromise, or a
  second registered repository that also offers a package of that name)
  publishes a new version with a payload in `OZOLogger.psm1`. The next time
  an operator runs this setup script, it installs that version as
  administrator. Installing doesn't run it; the next OZO script to import
  OZOLogger does, as administrator or as SYSTEM in a scheduled task. With
  `Update-Module` on every run, the script becomes an unattended update
  channel for a module that runs at the highest privilege on the machine.
- **Why Medium and not High:** exploitation needs a compromise of the
  publishing side, which OZO-Publish-PowerShell already guards (scoped,
  expiring key; hardware-token signing). The same risk exists when an
  operator installs OZOLogger by hand. What this script adds is doing it
  unattended, as administrator, always to the newest version, at a moment
  nobody is looking. **It becomes High in practice if Pshelly's
  `-ListAvailable` fix ships without this one**, because then every run
  performs an unchecked update.
- **Fix direction (Pshelly):** keep the install (D3); change how it's
  done, following `~/Git/Orchestrator/claude/knowledge/verified-module-upgrade.md`
  steps 2, 3 and 5, which already solve this exact problem:
  1. `-Repository PSGallery` on every PowerShellGet call, so no other
     registered repository can supply the package.
  2. Pin the version. Two acceptable shapes; the human chooses (see
     "Decisions"):
     - **(a) exact pin** (`-RequiredVersion`, today 1.2.1), bumped with
       each release of this script. Most predictable; machines get the
       version that was reviewed.
     - **(b) minimum version** plus the signer check, so newer OZOLogger
       releases are picked up without re-releasing this script. A new
       signing certificate would then make the check fail closed until
       this script is re-released with the new thumbprint.
  3. Don't use `Update-Module` or `Install-Module` to put files in place.
     `Save-Module -RequiredVersion ... -Repository PSGallery` into a new
     private folder, check every file with the procedure's
     `Test-OZOModuleFile` logic against the Sectigo thumbprint
     `19427FB7C35C0984D42122170FA173B9242D529D` (Valid, timestamped,
     thumbprint match; no other files apart from `LICENSE` and
     `PSGetModuleInfo.xml` beside the manifest), copy to a staging folder
     under `%ProgramFiles%\WindowsPowerShell\Modules\OZOLogger\`, check
     again there, then rename to the version folder. Never overwrite an
     existing version folder; never use `-SkipPublisherCheck` or `-Force` to
     get past a publisher error.
  4. If OZOLogger at or above the pinned version is already installed,
     leave it alone (no downgrade, no download).
  5. If the Gallery can't be reached or the check fails: install the
     provider anyway (it doesn't depend on OZOLogger), log an Error that
     names the module and the reason, and exit 1 so automation notices.
     The human may prefer a warning and exit 0 for offline machines; see
     "Decisions".
- **Why this is worth it despite the team's friction rule:** none of it
  touches the operator. The check is code inside the script; the trust
  anchor (thumbprint and version) is covered by the script's own Authenticode
  signature. The only cost is a release of this script when the OZOLogger
  pin or the signing certificate changes (the Sectigo certificate expires
  2027-09-14; its timestamped signatures stay valid after that, so an exact
  pin keeps working).
- **Side benefit:** it also fixes a functional failure. A machine with
  OZOLogger 1.1.0 or earlier (signed with the old SSL.com certificate)
  makes `Update-Module` throw `AuthenticodeIssuerMismatch`; the fallback
  `Install-Module` then warns that the module is already installed and the
  script logs "Installed the OZOLogger module" when it didn't. (From the
  verified-upgrade file's PowerShellGet analysis; the false "Installed" log
  is **Inferred**.)
- **Evidence:** OZOLogger 1.2.1 is the latest on the Gallery, and every
  code file in it (`OZOLogger.psd1`, `OZOLogger.psm1`) is Valid, signed by
  `19427FB7...529D` and timestamped. **Verified** today with `Save-Module`
  into a scratch folder in Windows PowerShell 5.1 (deleted afterwards;
  nothing was installed).
- **Tests (fail on the old code, pass on the fix):** with PowerShellGet
  and `Get-AuthenticodeSignature` mocked: (1) a saved copy whose signer
  thumbprint differs is not copied into Program Files and the run exits 1;
  (2) an unexpected extra file in the saved copy is refused; (3) every
  PowerShellGet call has `-Repository PSGallery` and the pinned version;
  (4) `Update-Module` is never called; (5) an already-installed version
  at or above the pin causes no download.

### L1 (Low): the default install scope puts code that elevated runs load into a folder unelevated code can change

- **Where:** `:232` (`Install-Module` without `-Scope`); `README.md:12`
  (`Install-Script` without `-Scope`).
- **Weakness:** CWE-732 (Incorrect Permission Assignment for Critical
  Resource), CWE-427 (Uncontrolled Search Path Element).
- **Evidence:** PowerShellGet 2.2.5 sets `$Scope = "CurrentUser"` when no
  scope is given, even in an elevated session, for both `Install-Module`
  (`PSModule.psm1:9655-9656`) and `Install-Script` (`:9932-9933`).
  **Verified** by reading the module on this workstation. (PowerShellGet
  1.0.0.1, shipped with Windows, defaults to AllUsers; **From memory**.)
- **Attack path:** the module (or this script) lands in the administrator's
  `Documents\WindowsPowerShell\...`, which the administrator's own
  unelevated processes can write to. Malware running unelevated as that
  administrator edits `OZOLogger.psm1` there; the next elevated OZO script
  imports it from that folder first (per-user module folders precede
  Program Files) and runs it elevated. The same applies to the setup script
  itself, which the README says to run elevated after installing it per
  user.
- **Why Low:** the attacker already runs code as the administrator's
  account, and Microsoft doesn't treat crossing UAC as a security boundary
  (its Windows security servicing criteria; **From memory**). Still, the
  fix is one parameter each, and it also fixes a real bug: OZO scripts
  running as SYSTEM or as other users won't find an OZOLogger installed in
  one admin's Documents folder.
- **Fix direction:** Pshelly: `-Scope AllUsers` on whatever M1's fix uses
  (the verified-upgrade copy into `%ProgramFiles%\WindowsPowerShell\Modules`
  already is all-users). Commela: `Install-Script
  ozo-windows-event-log-provider-setup -Scope AllUsers` in the README.
- **Test:** the install targets the all-users module folder (assert on the
  destination path, or on `-Scope AllUsers` if PowerShellGet is still
  called).

### L2 (Low): `wevtutil.exe` and the install folder are found through environment variables

- **Where:** `:70` (`Join-Path $Env:windir System32\wevtutil.exe`), `:67`
  (`$Env:ProgramFiles`).
- **Weakness:** CWE-426 (Untrusted Search Path).
- **Attack path:** an elevated process started through UAC builds its
  environment from the user's profile, including `HKCU\Environment`, which
  that user's unelevated processes can write. Setting a user-level
  `windir` there points `:70` at an attacker's `wevtutil.exe`, which this
  script then runs elevated. This is the pattern of the publicly known
  "windir" UAC-bypass technique. **Inferred** (from memory of that
  technique; not tested here, because it needs a user-wide environment
  change, and that belongs in the lab if the human wants proof).
- **Why Low:** same precondition as L1 (code already running as the
  admin's account; UAC is not a boundary).
- **Fix direction (Pshelly):** use `[Environment]::SystemDirectory` for
  `System32` and `[Environment]::GetFolderPath('ProgramFiles')` for Program
  Files, which come from Windows APIs rather than the process environment.
  It's a two-line change. Related functional bug for Pshelly: in 32-bit
  PowerShell on 64-bit Windows, `$Env:ProgramFiles` is `Program Files
  (x86)` while the registered path `%PROGRAMFILES%` is expanded by the
  64-bit Event Log service to `Program Files`, so the DLL is written where
  the service won't look. Not exploitable (only administrators can create
  the folder the service does look in), but the message text would be
  missing. **Inferred.**
- **Test:** with `$env:windir` set to a temporary folder inside the test,
  the resolved `wevtutil` path is still the real System32 one.

### L3 (Low): the embedded message DLLs have no recorded hash or test

- **Where:** `:271-272` (`$dllx86Base64`, `$dllx64Base64`), `:207`
  (written to Program Files), `MANIFEST.md:17-30`,
  `ozo-messages-compile.cmd`.
- **Weakness:** CWE-353 (Missing Support for Integrity Check).
- **What I checked (all Verified today, in scratch folders since deleted):**
  - Decoded, both are 2,560-byte resource-only DLLs: sections `.rdata` and
    `.rsrc` only, both read-only and non-executable; entry point 0; no
    import table; built by MSVC linker 14.42 at 2024-12-14 05:10:16 UTC;
    unsigned.
    - x86 SHA256 `54050EB63E2906CFF787AB62358E775175A4EB0212C581F4751B4D8D494DCD2A`
    - x64 SHA256 `175EFEFDF9E4EBDAA3A1461F86E01CE8DD57266DACB00B90F88CB43D27D9F1A9`
  - **Reproducible from `ozo-messages.man`:** rebuilding with
    `ozo-messages-compile.cmd`'s commands (mc and rc from SDK 10.0.26100,
    link 14.52) gives a `.rsrc` section **byte-identical** to the embedded
    one for both architectures. The 27 differing bytes per file are all
    linker metadata: the Rich header (toolchain versions), the PE and debug
    directory timestamps, and the linker minor version. So the blobs are
    exactly what the reviewed manifest compiles to.
  - The DLL installed on this workstation
    (`C:\Program Files\One Zero One\OZO-Windows-Event-Log-Provider\ozo-messages.dll`)
    has the x64 hash above.
- **Risk:** today, none. The gap is for the future: a reviewer can't read
  a base64 blob, so a changed blob in a commit or PR would pass review
  unnoticed and be written into Program Files by an elevated process. The
  impact of a malicious replacement is limited: message DLLs are loaded as
  resources (data), not executed (**From memory**: the event log API loads
  them as data files; and these have no entry point). The realistic harm is
  falsified message text or a malformed-resource parser bug, not direct code
  execution.
- **Fix direction:**
  - Pshelly: a unit test that decodes both strings and checks (1) their
    SHA256 against hashes recorded in the test and in `KNOWLEDGE.md`, and
    (2) the PE shape: only `.rdata` and `.rsrc` sections, none executable,
    entry point 0, no imports. Anyone changing the blob then has to change
    the recorded hash too, which a reviewer can see.
  - Optionally, a test tagged `Build`, run only on a machine with the SDK,
    that rebuilds from `ozo-messages.man` and compares `.rsrc` sections.
    That is the check I ran today.
  - Add `/Brepro` to the two `link` lines in `ozo-messages-compile.cmd` and
    `MANIFEST.md` so future builds are byte-reproducible with the same
    toolchain. **From memory** that `/Brepro` zeroes the timestamps; check
    it at the next rebuild. Don't rebuild now just for this: the current
    blobs are proven.
  - **Authenticode-signing the DLLs: not recommended.** The bytes are
    already covered by the script's own signature, the DLLs contain no
    code, and signing would add a token step to every rebuild for little
    gain. Revisit only if a customer runs application control that
    inventories DLLs in Program Files.

### L4 (Low): any interactive user can write to, forge in, and roll over the One Zero One log

- **Where:** the channel definition in the embedded manifest (`:286`)
  sets no `access` attribute; the log is 1 MB with overwrite.
- **Weakness:** CWE-345 (Insufficient Verification of Data Authenticity).
- **Evidence:** on this workstation, `wevtutil gl "One Zero One/Operational"`
  shows `isolation: Application`, `maxSize: 1052672`, `retention: false`,
  and a channel ACL giving `IU` (interactive users), batch and service
  logons `0x3` (read and write). **Verified** (read-only). That a standard
  user's `New-WinEvent -ProviderName "One Zero One"` is accepted is
  **Inferred** from that ACL; I didn't write a test event into the human's
  log.
- **Attack path:** a local standard user writes events that look like OZO
  script output ("account created", "task completed"), or writes about 1 MB
  of junk so genuine entries are overwritten.
- **Why Low:** it is the normal state for Application-isolated logs, the
  log is diagnostic rather than an audit trail, and restricting writes
  would break any OZO script that runs as a standard user, which is
  friction without a matching threat.
- **Fix direction:** none in code unless the human wants it. Document in
  GUIDE.md (Commela) that this log isn't tamper-proof and that nothing
  secret should be logged through it, since every interactive user can
  also read it. Linny is already down to look at size and retention; a
  larger log makes rolling it over harder.

### L5 (Low): no `SECURITY.md`; secret scanning and push protection are off

- **Where:** repository root; GitHub settings.
- **Evidence (Verified with `gh api`):** private vulnerability reporting is
  **enabled**; secret scanning, push protection and Dependabot security
  updates are **disabled**; `main` has no branch protection; there is no
  `.github/` folder and no CI.
- **Risk:** a finder of a flaw in an elevated, Gallery-published script
  has no stated route except a public issue. The script handles no secrets,
  but the human's repos sit next to `nugetkey.txt`-style files in other
  projects, and push protection is the cheap safety net.
- **Fix direction:** `SECURITY.md` (already planned for M5; Lawra for
  wording, Commela for the docs side) pointing at GitHub's private
  vulnerability reporting, saying which version is supported (the latest
  Gallery release) and how fixes reach operators (a new Gallery version;
  `Update-Script`). The human: turn on secret scanning and push protection
  (free for public repos). Dependabot has nothing to scan here; leave it.
  Branch protection follows the human's usual practice; not a finding.

## Informational

- **I1. File and folder permissions are sound.** The install folder
  inherits the standard Program Files ACL: Users get read and execute
  only, and `CREATOR OWNER` full control applies only to what an
  administrator creates. A standard user can't create `C:\Program
  Files\One Zero One`, can't plant the DLL or manifest before
  registration and can't replace them afterwards. **Verified** with
  `icacls` on this workstation's existing install. No other OZO script
  in the Orchestrator tree creates that folder (searched). The residual
  case, an administrator pre-creating the folder with weaker permissions,
  needs administrator rights already; an ACL check before writing is
  optional hardening, not recommended for the friction it adds to the code.
- **I2. `wevtutil` use is safe apart from L2.** An absolute path, no
  shell, the arguments built only from constants and the install path,
  every path quoted. The ignored exit codes (`:199`, `:211`, `:215`) are a
  correctness problem in Pshelly's review; their security side is that a
  failed registration is reported as success, so nobody looks.
- **I3. The fallback logger (`:265`) works but writes under someone else's
  name.** `New-WinEvent` binds the array positionally to `-Payload`
  (position 2), so KNOWLEDGE.md's hypothesis is settled: the call is
  valid. **Verified** from the cmdlet metadata. It writes event 4100 as
  `Microsoft-Windows-PowerShell` (level Information in its metadata, but
  the ID that PowerShell uses for engine error messages). Security
  monitoring that watches 4100 will see OZO setup chatter there. Not
  harmful; if Pshelly touches this function anyway, `Write-Verbose` or
  `Write-Information` before the provider exists would be cleaner. Its
  messages contain no secrets.
- **I4. The published script's signature is good.** Gallery 1.0.1:
  `Valid`, signer thumbprint `A3578C21BB902AFE618CF8E8E052607060227971`
  (the old SSL.com certificate, as recorded), timestamped by SSL.com. With
  the signature block removed, the text equals the repo's
  `45cb85c` copy and the current `development` copy. **Verified** by
  downloading the nupkg directly (its nuspec `<id>` and `<version>`
  checked). The next release will be Sectigo-signed by OZO-Publish-PowerShell
  2.0.0, and the consultant's post-publish check for scripts in
  `powershell-gallery-publishing.md` covers it. As far as I know, scripts have no
  PowerShellGet publisher check, so the certificate change won't block
  `Update-Script` (**From memory**; worth confirming in the lab
  release check).
- **I5. Pshelly's bugs that also have a security side.** `-WhatIf`
  (`:32`) makes real machine-wide changes and, once M1's path is live,
  downloads code as administrator during what the operator meant as a
  dry run. `-Remove` with no provider present installs it
  (`:166-180`). The `Compare-Object` bug (`:121`, `:144`) means a damaged
  or replaced DLL is never put right. All are on her must-fix list; each fix
  makes the script do only what the operator asked for, which is the
  security point too.
- **I6. When run as SYSTEM** (deployment tools often do), `$env:TEMP` is
  `C:\Windows\Temp`, where standard users can create files in
  subfolders. If M1 saves there, a planted extra file would be caught by
  the check (unexpected files fail) and by the second check in the
  staging folder, so it's covered. Saving under a folder created with an
  explicit administrators-and-SYSTEM-only ACL is still a tidy choice.
- **I7. No secrets in the repo or its history.** A pattern search of
  `git log --all -p` for keys, passwords and tokens found nothing.
  gitleaks isn't installed here, so this was a grep, not a scanner run.

## What I ran, read and couldn't check

- **Read in full:** `ozo-windows-event-log-provider-setup.ps1`,
  `ozo-messages.man`, `ozo-messages-compile.cmd`, `README.md`, `GUIDE.md`,
  `MANIFEST.md`, `CHANGELOG.md`, `.gitattributes`, `.gitignore`,
  `agents-documentation/DECISIONS.md`, `KNOWLEDGE.md`, the onboarding plan,
  `~/Git/Orchestrator/claude/knowledge/verified-module-upgrade.md` and
  `powershell-gallery-publishing.md`. **Sampled:** OZO-Publish-PowerShell's
  `KNOWLEDGE.md` (signing identities), PowerShellGet 2.2.5's
  `PSModule.psm1` (scope defaults).
- **Ran:** PE parsing of both decoded DLLs; a rebuild with the SDK and
  MSVC linker plus a section comparison; `Get-FileHash`,
  `Get-AuthenticodeSignature`, `icacls`, `wevtutil gl` and
  `Get-WinEvent -ListProvider` (all read-only); a direct nupkg download and
  signature check of Gallery 1.0.1; `Save-Module` of OZOLogger 1.2.1 to a
  scratch folder with signature checks; `gh api` for repo security
  settings; PSScriptAnalyzer 1.25.0 (only the known 27 `PSAvoidGlobalVars`
  and 4 trailing-whitespace; no security rules fired). All scratch folders
  were deleted.
- **Not done, deliberately:** registering, removing or re-running the
  provider; writing test events into the log; the HKCU `windir` proof
  (L2). These belong on the lab client VM, and only when the human asks.
- **Not available:** gitleaks, osv-scanner, Semgrep. Dependency scanners
  have nothing to scan here (no manifest or lock file; the one dependency is
  OZOLogger, covered by M1).
- **No CVE applies.** I found no published advisory for the components
  involved, and I cite none.

## Decisions for the human

1. **M1, how to pin OZOLogger:** (a) an exact version (today 1.2.1),
   re-released with this script, or (b) a minimum version plus the signer
   check, which picks up newer OZOLogger releases. I lean to (a): it's what
   the verified-upgrade procedure does ("install exactly what you checked"),
   and an operator who wants a newer OZOLogger can run that procedure.
2. **M1, when the OZOLogger step fails** (offline, or the check fails):
   exit 1 (my recommendation: automation notices) or a warning and exit 0
   (kinder to offline machines). The provider is installed either way.
3. **Ordering:** Pshelly's `Get-Module -ListAvailable` fix should ship in
   the same change as M1, never before it.
4. **L3:** accept my recommendation of a hash-pin test without Authenticode
   signing of the DLLs, or ask for DLL signing.
5. **L4:** accept that local users can write to the log (recommended, with
   a GUIDE.md note), or restrict channel writes, which breaks OZO scripts
   that run as standard users.
6. **L5:** turn on secret scanning and push protection for the repo.

None of these is critical or high, so nothing has to stay open as a
blocker; they are still the human's calls.

## For Pshelly

M1 (the verified install; reuse the procedure's step 1 function and
steps 2, 3 and 5 rather than writing a new check), L1 (`-Scope AllUsers`),
L2 (API-derived paths), L3 (hash and PE-shape tests), with the tests listed
under each finding failing on the current code first. Please don't let the
`-ListAvailable` fix land before M1.

## For Commela

`README.md:12`: `-Scope AllUsers` on `Install-Script` (L1). GUIDE.md: a
line saying the log is readable and writable by local interactive users,
so don't log secrets and don't treat it as an audit trail (L4).
`MANIFEST.md:17-18`: `/Brepro` on the link lines, and the recorded
DLL hashes (L3).

## For Lawra

`SECURITY.md` wording for M5 (L5), routed to GitHub's private
vulnerability reporting, which is already on. Also confirm whether the EU
Cyber Resilience Act's open-source steward and non-commercial carve-outs
cover a free Gallery script like this one. I expect they do, but that's
her field.

## For Linny

L4: channel size (1 MB) and retention, already on the plan for him, now
with a security reason (rollover). He might also check whether `-Remove`
leaves the DLL, the manifest and the publisher registry key behind. That's
untidy rather than a risk.
