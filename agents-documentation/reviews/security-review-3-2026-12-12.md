# Security review 3: D13/D14 changes for 1.1.0 (PaulBlart, 2026-12-12)

Scope: the uncommitted D13/D14 diff on `development` of
`ozo-windows-event-log-provider-setup.ps1`, with the NuGet bootstrap
confirmation that D13 asks for. Read-only review; no repo files changed
except this one.

## Summary

| # | Rating | Where | Finding | Recommendation |
|---|---|---|---|---|
| R1 | Low | `Install-OZONuGetProvider`, `:1352` | The NuGet provider bootstrap has **no** signature or hash check; integrity rests on TLS alone. Corrects my N2 inference (review 2), which meets D11's "revisit if" | Human re-decides. Recommended: accept for 1.1.0; optional preventive pin (option B) later |
| R2 | Informational | `Remove-OZOProviderFolder`, `:1013-1026`; `Remove-OZOItem`, `:617` | Recursive delete of a Program Files folder doesn't refuse a reparse point; not reachable by an unprivileged user | Optional one-line guard; no friction |
| R3 | Informational | `Get-OZOFileSha256`, `:1136` | Fine. Same sharing mode as `Get-FileHash`; signature and hash are two opens, but nobody unprivileged can write there | None |
| R4 | Informational | `Clear-OZOProviderLeftover`, `:676-704`, now on every run | Fine. Strict name regex, `-File`, admin-only folder | None |

Not found: no hole in `-WhatIf`/`ShouldProcess` or in the failure paths (see
"Checked and fine").

## R1 (Low): the NuGet provider bootstrap is unauthenticated beyond TLS

**Correction first.** In review 2 (N2) I wrote that PackageManagement's
`IsSignedAndTrusted`/`WinVerifyTrust` "points to an Authenticode check on
downloaded providers", marked Inferred. **That was wrong** for the
open-source code, and I withdraw it:

- `OneGet/oneget` `src/Microsoft.PackageManagement/Implementation/ProviderServicesImpl.cs:167-188`:
  `IsSignedAndTrusted` carries the comment "we are not using this function
  anywhere. Only MSI provider is using this method." Code search finds it
  called only from `MsiProvider.cs`. (Read with `gh api` and `gh search code`.)
- `src/Microsoft.PackageManagement.CoreProviders/Bootstrap/BootstrapProvider.cs:584`
  has the comment "verify the package integrity (ie, check if it's digitally
  signed before installing)", but no code under it does that.
- `BootstrapRequest.cs:196-215` (`DownloadAndValidateFile`) checks a SHA-512
  or SHA-256 hash only when the provider's swidtag has a `<Payload>`. When
  there's none it says "We let the providers that are already posted in the
  public continue to be installed", and installs the file unchecked.
- The live feed has no payload hash. **Verified** today, metadata only:
  `https://go.microsoft.com/fwlink/?LinkID=627338&clcid=0x409` returns 302
  to `https://cdn.oneget.org/providers/providers.masterList.feed.swidtag`.
  That lists `nuget-2.8.5.208.package.swidtag`, which has a single
  `installationmedia` link to
  `https://cdn.oneget.org/providers/Microsoft.PackageManagement.NuGetProvider-2.8.5.208.dll`
  and no `<Payload>`. The CDN is Azure Front Door (`x-azure-ref` header).
  The old `onegetcdn.azureedge.net` host is gone from the chain.
- `BootstrapRequest.cs:276-278` refuses non-HTTPS links, so TLS is the one
  control in place.
- **Uncertainty:** the source I read is the open-source PackageManagement
  (1.1 to 1.4). The in-box 1.0.0.1 binary is what bootstraps on a clean 5.1
  machine, and I couldn't read its source. Review 2 found the same
  `IsSignedAndTrusted`/`WinVerifyTrust` strings in it, which fits the same
  design, but I can't rule out a difference.

**Attack path.** Someone who can serve their own bytes for `cdn.oneget.org`
(or for the fwlink redirect) to a machine at the moment it bootstraps gets a
DLL loaded into an elevated process, so code running as administrator or
SYSTEM. Who could do that:
1. Someone who compromises Microsoft's CDN, its origin or the fwlink. Very
   unlikely.
2. A TLS-inspecting proxy whose root certificate the machine trusts. Its
   operator, or anyone who owns the proxy, could swap the DLL. This is the
   realistic case in corporate networks, but that party is already trusted
   with all of the machine's TLS.
3. Someone who takes over the `oneget.org` domain if it ever lapsed.
   Speculative; I couldn't check who registered it (the RDAP lookup timed
   out).

**What D13 changes.** It's still not new exposure: an administrator's first
`Install-Module`, or the command the script's own warning suggests, does the
same download. But the script now does it **automatically and silently**,
possibly as SYSTEM across a fleet from a deployment tool, which widens the
blast radius of a CDN-side compromise. Every byte of OZOLogger itself is
still pinned (N1), so the gap is only the NuGet DLL.

**Rating: Low.** Impact would be high (admin or SYSTEM code execution), but
exploitation needs a Microsoft CDN compromise or a trusted MITM, and only
during the bootstrap window on a clean machine. Not in KEV, no CVE; this is
a design property, not a published vulnerability. Closest weaknesses:
CWE-494 (Download of Code Without Integrity Check) and CWE-829.

**Options for the human** (D11's revisit trigger, "PackageManagement's
signer check on the NuGet download is shown to be weak", is met, so this
needs an explicit decision):

- **A. Accept as is for 1.1.0 (recommended for this release).** No code
  change. Record in DECISIONS that the bootstrap has TLS only, with no
  signature or hash check.
- **B. Preventive pin, no operator friction (recommended as a later
  hardening, or now if Pshelly has time).** When the provider is missing,
  don't call `Install-PackageProvider`. Instead the script:
  - downloads the 2.8.5.208 DLL from the URL above, over HTTPS, into a
    hidden temporary folder;
  - checks its SHA256 and that its Authenticode signature is Valid and by
    Microsoft;
  - only then moves it to
    `%ProgramFiles%\PackageManagement\ProviderAssemblies\nuget\2.8.5.208\Microsoft.PackageManagement.NuGetProvider.dll`.

  This mirrors the OZOLogger pin, at about 25 lines. The copy installed on
  this workstation has SHA256
  `DE2EBFE08D13AB88EFC596DCC2AA39982EBC61366A6A222789FADF8F902EFC4A`,
  signer thumbprint `98ED99A67886D020C564923B7DF25E9AC019DF26`
  (CN=Microsoft Corporation, certificate expired 2017-11-02 but timestamped,
  so Valid). **Pshelly must confirm the hash against a freshly downloaded
  copy in the lab before pinning it**, because I didn't download the DLL.
  The provider version has been frozen for years, so the pin should rarely
  need updating.
- **C. Drop PowerShellGet for the download** (review 2 N2 option 3: fetch the
  `.nupkg` directly and run the existing checks). This removes the NuGet
  provider entirely. It's more code than B, and now more justified than in
  review 2, since the script installs the provider explicitly.
- **Not worth it: a signer check after `Install-PackageProvider`.** It only
  detects. PackageManagement loads the provider into the elevated process
  as part of the install, and `Save-Module` loads it moments later anyway.
  (That the install itself loads it is **from memory**; `Save-Module`
  loading it is certain.) By the time the check runs, any malicious code has
  already run, so it adds code without preventing anything.
- **Not worth it: pinning `-RequiredVersion 2.8.5.208`.** It adds no
  integrity, because the feed still decides which bytes come back. It only
  avoids silently picking up a future "latest" version, so it's harmless but
  cosmetic.

**Tests if B is chosen:** one test where a fake download with the wrong
hash is refused, nothing is placed under `ProviderAssemblies`, and the run
exits 1 (`NuGetUnavailable`). It fails on the current code, which has no
check. A second test for a signature that's valid but not Microsoft's.

## R2 (Informational): recursive delete doesn't refuse a reparse point

- **Where:** `Remove-OZOProviderFolder` calls `Remove-OZOItem`
  (`Remove-Item -LiteralPath ... -Recurse -Force`, `:617`) on
  `%ProgramFiles%\One Zero One\OZO-Windows-Event-Log-Provider`, then on the
  parent when it's empty. D14 adds a second trigger: `-Remove` with no
  provider registered.
- **Weakness:** CWE-59 (link following). From memory, Windows PowerShell
  5.1's `Remove-Item -Recurse` can descend into a junction's target rather
  than just unlinking it (fixed in PowerShell 6+). **Unverified on 5.1
  here.**
- **Why it's not exploitable:** the path comes from
  `[Environment]::GetFolderPath(ProgramFiles)` plus constants, so there's no
  user input. The folder ACL on this workstation (**Verified** with
  `Get-Acl`) is inherited from Program Files: BUILTIN\Users have
  ReadAndExecute only, and Administrators, SYSTEM and TrustedInstaller have
  Full. Only an administrator can plant a junction there, and an
  administrator can already delete anything. D14 doesn't change who can
  plant.
- **Direction (optional, no friction):** the same guard
  `Clear-OZOModuleLeftover` already uses (`:1304`). Skip with a warning if
  the provider folder or its parent has `FileAttributes.ReparsePoint`.
  Defence in depth only; fine to leave for a later release. Owner: Pshelly.

## R3 (Informational): `Get-OZOFileSha256`

- `[System.IO.File]::Open(..., Read, FileShare.Read)` is the same mode as
  `File.OpenRead`, which is what `Get-FileHash` used. Other writers are
  locked out while it hashes, and readers aren't, so nothing is lost
  compared with `Get-FileHash`. Both streams are disposed in `finally`. The
  output is uppercase hex with no separators, which matches the pins.
  `IsPathRooted` validation is fine.
- `Get-AuthenticodeSignature` and the hash open the file separately, so in
  theory the file could be swapped between them (CWE-367). The files are in
  admin-only folders under `ModuleRoot`, and the staged copy is checked
  again before its final move, so no unprivileged party can win that race.
  No action needed.

## R4 (Informational): `.old-<id>` and `.new-<id>` cleanup on every run

- The regex `^ozo-messages\.(dll|man)\.(new|old)-[0-9a-f]{32}$` with `-File`
  only matches the script's own leftovers, in an admin-only folder.
  Deleting a symbolic-link file would remove only the link. Failures go to
  the verbose stream and are honoured by `ShouldProcess`.
- Moving it onto the "already current" path adds no exposure. No action
  needed.

## Checked and fine

- **`-WhatIf`:** `Install-OZOLoggerModule` returns `Skipped` at its
  `ShouldProcess` (`:1408` region) before `Install-OZONuGetProvider` is ever
  reached, so `-WhatIf` downloads and installs nothing. `Get-PackageProvider
  -ListAvailable` is read-only and doesn't bootstrap.
- **`-Confirm`:** a "yes" to installing OZOLogger also installs NuGet with
  `-Confirm:$false`, with no separate prompt. The help text now says so.
  Acceptable: a prompt wouldn't show anything the operator could judge
  (review 2 N2).
- **Failure paths:** `return "NuGetUnavailable"` from inside the nested
  `try` still runs both `finally` blocks, so TLS settings are restored and
  the hidden `.save-`/`.verify-` folders are deleted. A bad provider
  `Version` string throws inside the `try`, and that also ends in
  `NuGetUnavailable`, exit 1. Failing closed is right.
- **Exit 1 on `NuGetUnavailable` (D14):** no security concern, and failing
  loudly helps deployment tools notice.
- **`Set-OZOProviderChannel`** warns after the channel is enabled again: an
  improvement, since the warning about a disabled channel is no longer lost.
- **TLS:** only adds TLS 1.2 and restores the original setting afterwards.
  No `ServerCertificateValidationCallback`, `Invoke-Expression`, `-Source`
  or repository changes anywhere in the script (grep).
- **`Get-PackageProvider -ListAvailable`** may also count a provider in the
  running administrator's own `%LOCALAPPDATA%`. That's the same principal,
  so it isn't a privilege boundary.
- **`Wait-OZOFileRelease`** is bounded to 1 to 60 seconds. Nothing to
  report.

## What I read, ran and couldn't check

- **Read in full:** the script diff; DECISIONS D3, D11, D13, D14; review 2
  N2.
- **Read in part:** the script at `:263-345`, `:595-725`, `:1290-1530`;
  review 2.
- **Ran:**
  - `gh api` and `gh search code` on OneGet/oneget;
  - `curl` of the fwlink and the two swidtags (metadata only; the DLL wasn't
    downloaded);
  - `Get-AuthenticodeSignature` and `Get-FileHash` on the installed
    provider DLL;
  - `Get-Acl` on `%ProgramFiles%\One Zero One`.
- **Couldn't check:**
  - the in-box PackageManagement 1.0.0.1 source;
  - the registrant of `oneget.org`;
  - the 5.1 junction behaviour of `Remove-Item -Recurse`;
  - the test suite, which I didn't run (read-only job; Commela was editing
    at the same time).

## For Pshelly

- R1 option B, if the human chooses it, with the two tests above.
- R2 guard, optional.

## For Commela

- If the human accepts R1 (option A), DECISIONS and the script's comments
  should stop implying the bootstrap is signature-checked. Review 2's N2
  wording ("points to an Authenticode check") is superseded by this review.
  `KNOWLEDGE.md` could say that the NuGet bootstrap is checked by TLS only.

No Lawra section: nothing here has licence or compliance implications.
