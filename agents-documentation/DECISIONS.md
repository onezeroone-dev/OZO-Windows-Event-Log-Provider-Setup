# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agents-documentation and the CLAUDE.md
  pointer) is done on the existing `development` branch. Decided by the
  human, 2026-12-04.
- **Alternatives:** working on `main`; a new dedicated onboarding branch.
- **Why:** the human squash-merges feature work into `main`, and
  `development` is the project's existing working branch.
- **Revisit if:** the human merges `development` or asks for a different
  branch for the review and test work.

## D2: No ARM64 support (2026-12-12, the human)

- **Decision:** the script doesn't support ARM64 Windows. It keeps rejecting
  ARM64 machines, and the review shouldn't add ARM64 builds of the message
  DLLs.
- **Alternatives:** building and embedding ARM64 DLLs.
- **Why:** the human's call; ARM64 isn't a target for OZO's Windows tooling.
- **Revisit if:** the human asks for ARM64.
- **Consequence:** the rejection must stay a clear, honest failure (a
  message and exit 1), and the unit tests cover it.

## D3: The script keeps installing OZOLogger (2026-12-12, the human)

- **Decision:** the script keeps installing (or updating) the OZOLogger
  module from the PowerShell Gallery when it runs, rather than asking
  operators to install it first.
- **Alternatives:** a README step to install OZOLogger first, as the other
  OZO scripts do.
- **Why:** the human's call; the script sets up logging on a machine, and
  OZOLogger is part of that.
- **Revisit if:** PaulBlart's security read of the run-time install raises a
  finding the human won't accept. His review may still change *how* it
  installs (for example pinning the repository or a minimum version, and the
  verified-upgrade check in `claude/knowledge/verified-module-upgrade.md`),
  but not *whether*.

## D4: Windows PowerShell 5.1 only (2026-12-12, the human)

- **Decision:** the supported target is Windows PowerShell 5.1. The script
  gains `#Requires -Version 5.1`; it must still parse in PowerShell 7, but
  PowerShell 7 isn't tested or supported.
- **Alternatives:** supporting 5.1 and 7, with both in the test matrix.
- **Why:** Windows event logging is native to 5.1, it matches the AD
  scripts, and it halves the test matrix.
- **Revisit if:** an operator needs to run it from PowerShell 7.

## D5: Onboarding plan approved (2026-12-12, the human)

- **Decision:** plan variant 1 is Selected, amended to add a release
  milestone (M5: Lawra, `SECURITY.md`, Contesta, `merge-release`, the human
  publishes with OZO-Publish-PowerShell 2.0.0, the consultant verifies). The
  plan's lab-expiry warning was outdated (the lab was rebuilt on 2026-12-07)
  and is removed.
- **Why:** the same cycle brought the two AD scripts to 1.0.0.
- **Revisit if:** the human changes the scope.

## D6: Fix scope and behaviour after the M2 and security reviews (2026-12-12, the human)

The human accepted all of the consultant's recommendations on the two
reviews (`reviews/m2-code-review-2026-12-12.md`, Pshelly;
`reviews/security-review-2026-12-12.md`, PaulBlart).

- **Fix scope:** all eight must-fix (MF1-MF8) and all nine should-fix
  (SF1-SF9) findings, and PaulBlart's M1 and L1-L3. Pshelly decides the
  consider items one by one; any that changes behaviour for operators goes to
  the human first. Every bug fix gets a test that fails on the old code.
- **`-Remove`** unregisters the provider and also deletes the DLL, the
  manifest and the provider's folder in Program Files (SF4). On a machine
  without the provider it reports "nothing to remove" and exits 0.
- **OZOLogger** is ensured on every run, including when the provider is
  already current (SF5, as D3 reads). It's pinned to exactly 1.2.1, installed
  from `PSGallery` with `-Scope AllUsers`, and checked against the publisher's
  signing certificate as in the verified-upgrade procedure (PaulBlart M1, L1).
  A new OZOLogger release needs a release of this script to raise the pin.
  M1 ships together with the `Get-Module -ListAvailable` fix (MF5).
- **When OZOLogger can't be ensured** after the provider step succeeded: a
  failed signature or version check exits 1 (possible attack); an
  unreachable Gallery logs a warning and exits 0 (the provider is fine). The
  two reviewers disagreed (Pshelly: exit 0; PaulBlart: exit 1); this is the
  consultant's split, accepted by the human.
- **`#Requires -PSEdition Desktop`** as well as `#Requires -Version 5.1`
  (D4): PowerShell 7 refuses the script honestly, and it still parses there.
- **Message DLLs:** a hash-pin and file-shape unit test; no Authenticode
  signing (PaulBlart L3; they're resource-only and rebuild identically).
- **Log write access:** any local user can write to the One Zero One log.
  Accepted and documented in GUIDE.md (PaulBlart L4); restricting it would
  break OZO scripts that run as standard users.
- **GitHub:** secret scanning and push protection turned on (PaulBlart L5).
- **Alternatives** and reasoning for each are in the two review files.
- **Revisit if:** Linny's lab checks show the DLL is locked in normal use
  (affects how MF8 is fixed), or OZOLogger's release pace makes the exact pin
  a burden.

## D7: 32-bit relaunch, log channel and size, after Linny's checks (2026-12-12, the human)

From `reviews/linny-lab-checks-2026-12-12.md`.

- **32-bit PowerShell on 64-bit Windows:** the human confirmed that the
  released script writes the DLL to the wrong place there. The script
  detects a 32-bit process on a 64-bit OS and relaunches itself in 64-bit
  Windows PowerShell (`Sysnative`), passing on its parameters and the child's
  exit code, as OZO-AD-Windows-Enable-BitLocker and
  OZO-Windows-Support-Doctor do. Pshelly checks and improves that pattern
  rather than copying it blindly.
- **Disabled channel:** on the "already current" path, the script
  re-enables the One Zero One Operational channel if it's disabled, with a
  Warning.
- **Log size:** 20 MB (`wevtutil sl /ms:20971520`), circular (oldest events
  overwritten). Never shrink a larger size an administrator set; read
  `maxSize` before `um` and restore the larger size after `im`, so updates
  stop resetting it. Applies to existing installs too (the "already
  current" path). 1 MB was the schema minimum, and the human's workstation
  log was full after about 1,400 events.
- **Purge on `-Remove`:** no opt-in purge switch for now; `-Remove` leaves
  the `.evtx` history. Can be added later without breaking callers.
- **Lab checks** (does the service hold the DLL; what `um` leaves in the
  registry): done with the integration tests on the lab client VM, not
  separately. The MF8 fix is already safe for the locked case.
- **Revisit if:** the lab shows the service doesn't hold the DLL, or 20 MB
  proves too small on busy servers.

## D8: Embed the manifest as base64 of ozo-messages.man (2026-12-12, the human)

- **Decision:** the script no longer carries the manifest as a multi-line
  string (`$manifestXML`). It embeds the exact bytes of the repo's
  `ozo-messages.man` as base64, like the DLLs, and decodes them when it
  writes the manifest at install time. A unit test checks that the base64
  decodes to the bytes of `ozo-messages.man`, and the hash-pin test covers
  it with the DLLs. MANIFEST.md documents regenerating the base64 after
  changing `ozo-messages.man`.
- **Alternatives:** a separate `manifest.xml` file (the human's first idea;
  dropped because `ozo-messages.man` is already the source the DLLs are
  built from, and a third copy could drift); keeping the here-string.
- **Why:** byte-exact output, so line endings and whitespace can't drift, and
  comparing with an installed copy is a plain byte comparison.
- **When:** Pshelly's next pass, after the current fixes.

## D9: Pshelly's open choices from the fixes (2026-12-12, the human)

- **C7 (choose the DLL by OS bitness):** skipped. Linny verified bitness
  doesn't matter for a resource-only message DLL, so it would only change
  which DLL some machines get.
- **Log retention:** the script never passes `/rt`. New installs get the
  default (circular); an administrator's retention choice on an existing
  install is left alone.
- **Local failure installing OZOLogger** (for example the final move into
  the all-users module folder fails): exit 1. D6 covered only the
  unreachable-Gallery (warn, exit 0) and failed-check (exit 1) cases.
- **The 32-bit relaunch uses `-ExecutionPolicy Bypass`:** accepted, since it
  reruns the file the operator already started. PaulBlart confirms in his
  read of the new code.
- **One-time reinstall:** every machine set up by 1.0.1 has a UTF-16
  manifest, so its first run of the new version does one `um`/`im` (D8
  consequence). Accepted; it's in the CHANGELOG.
- **Version (leaning, final at merge-release):** 1.1.0, unless there's
  strong evidence for 2.0.0. The consultant checks against
  `claude/knowledge/releases-and-publishing.md` before `merge-release`.

## D10: Version 1.1.0 (2026-12-12, the human)

- **Decision:** the next release is **1.1.0**.
- **Alternatives:** 2.0.0, to mark that PowerShell 7 is now refused
  (`#Requires -PSEdition Desktop`, D6).
- **Why:** nothing documented breaks. Failures exiting 1, `-Remove`
  working, update detection and the larger log are fixes or approved
  additions (`claude/knowledge/releases-and-publishing.md`: minor bump for
  backwards-compatible changes). PowerShell 7 was never supported; the
  CHANGELOG says plainly that it's now refused.
- **Revisit if:** an operator reports relying on PowerShell 7.

## D11: PaulBlart's second read (2026-12-12, the human)

From `reviews/security-review-2-2026-12-12.md`.

- **N1 (Low): pin the OZOLogger files' SHA256 hashes** as well as checking
  their signatures, in both checks and on the already-installed path. A
  correctly signed file with the wrong bytes fails, exit 1. A new OZOLogger
  pin updates the version and the hashes together.
- **N2: the NuGet provider bootstrap** on a clean 5.1 machine is accepted
  as a residual risk (not new exposure; any first `Install-Module` does the
  same).
- **Also done in the same pass (consultant's call, no behaviour change):**
  N7 cleanup of leftover `.save-`/`.verify-` folders, and the N8 wording
  ("1.2.1 or newer is trusted without a check") in the docs.
- **Revisit if:** PackageManagement's signer check on the NuGet download is
  shown to be weak.

## D12: Keep the screenshot (2026-12-12, the human)

- **Decision:** keep `ozo-windows-event-log-provider.png` as it is, although
  it shows the human's username and a computer name.
- **Alternatives:** crop it; retake it on an AD lab VM with the names blurred.
- **Why:** Lawra rated it hygiene, not a risk: it's the human's own data, the
  username is implied by the public author email, and the image has been
  public since 2024-12-13, so cropping wouldn't remove it from history.
- **Revisit if:** the screenshot is retaken anyway (for example to show
  1.1.0's output); then blur the User and Computer rows.

## D13: Lab-run findings (2026-12-12, the human)

From the integration run at the end of `reviews/linny-lab-checks-2026-12-12.md`.
The human took the consultant's recommendation on all five.

- **Bug 1 (I6): fix.** `Set-OZOProviderChannel` logs "was disabled;
  enabling it" only after `wevtutil sl /e:true` succeeds, so the warning
  lands in an enabled channel.
- **Bug 2 (I5): fix.** `Test-OZOModuleFile` hashes with
  `[System.Security.Cryptography.SHA256]` instead of `Get-FileHash`, which
  returns nothing under `-File -WhatIf` on 5.1. A unit test runs the script
  with `-File -WhatIf` and the OZOLogger fixture installed.
- **SF9: the script installs the NuGet provider itself** when it's missing
  (`Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force
  -Scope AllUsers`), so the OZOLogger install D3 promises works under
  `-NonInteractive`. A failure there gets its own accurate warning, not
  "Gallery can't be reached". This is the bootstrap D11 N2 accepted as a
  residual risk, now done explicitly; PaulBlart confirms before release.
- **`.old-<id>` leftovers: cleared on every run**, including the "already
  current" path; files still mapped are skipped quietly. The `.old` warning
  wording is fixed.
- **`-Remove` right after `wevtutil um`:** one retry after about 2 seconds,
  then the existing warning.
- **Alternatives:** keep warning about NuGet with correct wording, or
  install it behind an opt-in switch; wording-only for `.old`; no retry.
- **Why:** each fix makes the script do what its docs already promise,
  without new switches; defaults and exit codes are unchanged except that
  `-WhatIf` no longer exits 1 wrongly.
- **Revisit if:** an operator objects to the machine-wide NuGet provider
  install; then put it behind a switch.

## D14: NuGet failure exit code; leftover folder after -Remove (2026-12-12, the human)

Follow-ups from Pshelly's D13 work.

- **NuGet provider install fails: exit 1** (with the warning naming the
  provider and the command to run). Alternative: exit 0, matching an
  unreachable Gallery, which stays exit 0. Why: deployment tools should
  notice that OZOLogger wasn't installed. Note: an offline client that
  already has NuGet still exits 0 (unreachable Gallery), so the two network
  failures differ by design.
- **A second `-Remove` deletes a leftover provider folder.** When no provider
  is registered but its folder is still there (an earlier `-Remove` couldn't
  delete it), `-Remove` deletes the folder and exits 0; the earlier warning
  says to run the script with `-Remove` again later. Alternative: reword the
  warning to say delete it by hand. Why: rerunning is what an operator would
  try anyway.
- **Revisit if:** operators report exit 1 from offline clients as noise.

## D15: PaulBlart's third read (2026-12-12, the human)

From `reviews/security-review-3-2026-12-12.md`. Nothing critical, high or
medium.

- **R1 (Low): accept the NuGet provider bootstrap for 1.1.0, protected by
  HTTPS only.** PaulBlart withdrew D11 N2's premise: PackageManagement doesn't
  check a signature on the bootstrap download, and the feed lists no hash.
  No doc or comment may imply the bootstrap is signature-checked.
  **Alternatives:** B, pin NuGet 2.8.5.208 by SHA256 and Microsoft signer and
  place the DLL directly (about 25 lines; ties the script to that exact URL
  and file); C, drop PowerShellGet and download OZOLogger directly.
  **Why:** same exposure as any first `Install-Module`; swapping the file needs
  Microsoft's CDN or a TLS-inspecting proxy the machine already trusts.
  OZOLogger itself stays signature- and hash-pinned (D11 N1).
  **Revisit if:** the script is deployed widely as SYSTEM, or for a later
  release (option B).
- **R2 (Informational): add the reparse-point check** to
  `Remove-OZOProviderFolder` (the folder and its parent), as
  `Clear-OZOModuleLeftover` already does. Defence in depth, no friction.
- R3, R4: no action.
