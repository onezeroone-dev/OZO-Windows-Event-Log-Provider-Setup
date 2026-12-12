# Status: resume here

Last handoff: 2026-12-12

The onboarding plan is Selected (D5) and M2 is done:
[Pshelly's code review](reviews/m2-code-review-2026-12-12.md),
[PaulBlart's security review](reviews/security-review-2026-12-12.md) and
[Linny's checks](reviews/linny-lab-checks-2026-12-12.md) (lab VMs were off,
so two questions wait for the integration tests). The human's choices are
D2 to D9. Pshelly rewrote the script into plain functions and fixed
everything in scope (MF1-MF8, SF1-SF9, PaulBlart M1 and L1-L3, D7 32-bit
relaunch, channel re-enable and 20 MB log, D8 manifest as base64 of
`ozo-messages.man`). **Unit suite: 161 passed, 0 failed on Windows
PowerShell 5.1** (run by the consultant 2026-12-12; the whole-script tests
fail 55 of 65 against 1.0.1). PSScriptAnalyzer: 0 findings. Contesta hasn't
audited yet. The integration tests are written but not run. The version is
still 1.0.1 with an "Unreleased" CHANGELOG entry; the human leans to 1.1.0
(D9).

## Blocker

None.

## Next steps

1. **PaulBlart and Commela, in parallel** (each on their own files):
   - PaulBlart reads the new code: the OZOLogger save-verify-copy path,
     `Save-Module -Force` bootstrapping NuGet unchecked, the relaunch with
     `-ExecutionPolicy Bypass` (D9), and anything new. Output: append to
     `reviews/security-review-2026-12-12.md` or a dated second file.
   - Commela: plan section (c) plus README prose, GUIDE.md log-access note
     (PaulBlart L4), `-Remove` leaves the `.evtx` history, log size and
     retention (D7), MANIFEST.md `/Brepro` and the D8 regeneration command
     (in KNOWLEDGE.md, "Environment and commands"), house-style help on the
     new functions, CHANGELOG wording, the per-user OZOLogger shadowing
     note, and README credits from the Contributors list in README.md here.
     Her comment edits touch the script, so rerun the unit suite after.
2. **Lawra:** `SECURITY.md` (PaulBlart L5), licence and copyright line,
   credits, and the EU Cyber Resilience Act note.
3. **Integration tests on the AD lab client VM** (Pshelly or Linny):
   `.\Tests\Invoke-IntegrationTests.ps1 -LabComputerName <client VM>`,
   elevated. Before starting the lab, read `~/Git/Orchestrator/.claims/` and
   coordinate with any live session using it (`claude/labs/README.md`).
   I3, I7 and I10 answer Linny's open questions (does the Event Log service
   keep the DLL mapped; what `um` leaves); I2, I6 and I7 test whether
   `wevtutil sl` takes `/e:true` and `/ms:` together (Hypothesis).
4. **Contesta's audit and official run**, once nobody is editing the files.
5. **`merge-release`** with the version decided (1.1.0 unless the
   releases knowledge gives strong evidence for 2.0.0), then the human
   publishes with OZO-Publish-PowerShell 2.0.0 and the consultant verifies
   (`claude/knowledge/powershell-gallery-publishing.md`).

## Done but unverified

- The 32-bit relaunch's exit 3010 is tested with mocks only (0 and 1 with
  real SysWOW64 runs).
- `Save-Module -Force` on a clean 5.1 machine (SF9): integration test I9 only.
- Everything that registers or removes the real provider: integration tests.

## Open questions

- Version: 1.1.0 or 2.0.0 (D9; decided before `merge-release`).
