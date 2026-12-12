# Status: resume here

Last handoff: 2026-12-12

Release 1.1.0 (D10) is close. Reviews are done: Pshelly's code review,
PaulBlart's two security reads (no critical or high), Commela's docs pass and
Lawra's licence pass (SECURITY.md, GPL-2.0-only header), all in
[reviews/](reviews/) and decisions D2 to D12. **Unit suite: 180 passed, 0
failed on Windows PowerShell 5.1** (consultant's run 2026-12-12; 59 of 69
whole-script tests fail against 1.0.1); PSScriptAnalyzer 0 findings.
**The integration run on the AD lab client (2026-12-12, Pshelly) found two
real script bugs** and answered every open lab question; results are at the
end of [reviews/linny-lab-checks-2026-12-12.md](reviews/linny-lab-checks-2026-12-12.md).
Contesta hasn't audited yet. The AD lab VMs are Off again.

## Blocker

The human's choices on the lab findings (next step 1).

## Next steps

1. **Ask the human** about the lab findings (consultant's recommendation in
   brackets), then record a D13:
   - **Bug 1, I6:** `Set-OZOProviderChannel` logs "was disabled; enabling
     it" *before* `wevtutil sl /e:true`, so the warning goes into the
     disabled channel and vanishes. [Fix: log after `sl` succeeds.]
   - **Bug 2, I5:** `-WhatIf` exits 1 whenever OZOLogger 1.2.1 is already
     installed: under `-File -WhatIf`, 5.1's `Get-FileHash` returns nothing
     and StrictMode fails. [Fix: hash with
     `[System.Security.Cryptography.SHA256]` in `Test-OZOModuleFile`; add a
     unit `-File -WhatIf` test with the OZOLogger fixture installed.]
   - **SF9, NuGet bootstrap:** on a client without the NuGet provider,
     `Save-Module -Force` throws under `-NonInteractive`, the script logs a
     misleading "Gallery can't be reached" warning and exits 0 without
     OZOLogger. `Install-PackageProvider -Name NuGet -MinimumVersion
     2.8.5.201 -Force -Scope AllUsers` works non-interactively. [Ask: should
     the script install the NuGet provider itself (machine-wide change,
     Microsoft-signed; PaulBlart to confirm), or keep warning with correct
     wording? Consultant leans to installing it, since D3 says the script
     installs OZOLogger.]
   - **`.old` leftovers:** the "already current" path doesn't clear `.old-<id>`
     files a mapped DLL left behind. [Clear them on every run, and fix the
     warning wording at the `.old` message.]
   - **`-Remove` right after `um`:** the DLL stays mapped a few seconds.
     [Keep the warning; optionally one short retry. Linny's view welcome.]
2. **Pshelly** fixes what the human picks, test first; then rerun the unit
   suite (`env -u PSModulePath powershell.exe -NoProfile -ExecutionPolicy
   Bypass -File Tests/Invoke-UnitTests.ps1` from Git Bash) and
   PSScriptAnalyzer (command in KNOWLEDGE.md). Commela adjusts wording.
   Rerun the affected integration tests (I5, I6, I9) on the lab client after
   coordinating with live sessions (`claude/labs/README.md`; the client isn't
   clean, see `claude/labs/ozo-ad-lab.md`).
3. **Contesta's audit and official run**, once nobody is editing. She
   checks the N1 tests (E11, M8) use a valid signature with the right
   thumbprint on wrong bytes. Credit her in README.md afterwards.
4. **`merge-release`** as 1.1.0, then the human publishes with
   OZO-Publish-PowerShell 2.0.0 and the consultant verifies
   (`claude/knowledge/powershell-gallery-publishing.md`).

## Done but unverified

- The 32-bit relaunch's exit 3010 is tested with mocks only.
- PaulBlart's question whether Event Viewer's User field reliably records
  the writing account (GUIDE.md could then say so). Not blocking.

## Open questions

- Next step 1's five items.
