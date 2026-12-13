# Status: resume here

Last handoff: 2026-12-12

**Version 1.1.0 is released and on the PowerShell Gallery** (2026-12-12),
signed and verified against the tag
(https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/releases/tag/v1.1.0).
All milestones in PLAN.md are done. Before the merge: integration run 3 on
the AD lab client passed 13 of 13
([reviews/integration-run-3-2026-12-12.md](reviews/integration-run-3-2026-12-12.md)),
and Contesta's audit was green and sound (222 unit tests passed, 0 failed on
Windows PowerShell 5.1; PSScriptAnalyzer 0 findings on 5.1 and 7; 18 of 19
mutants killed, IDs in LOG.md). The AD lab VMs are Off.

## Blocker

None.

## Next steps

1. **Ask the human** whether to do a small test-only cycle now (step 2) or
   move to the next OZO Systems Automation script (its global STATUS, next
   step 1). Test-only changes need no new release.
2. **Test gaps, for Pshelly** (Contesta's findings, all low):
   - Mutant MO survived: add `@{ Version = "10.0.0.0" }` to the
     "does nothing when NuGet ... is installed" cases in the
     `Install-OZONuGetProvider (SF9)` Describe, `Tests/Unit/Functions.Tests.ps1`
     (catches a text comparison of versions in `Install-OZONuGetProvider`).
   - I11 (`Tests/Integration/Provider.Integration.Tests.ps1`, around line
     200) only asserts exit 0; assert that the leftover folder was deleted
     (or the "couldn't be deleted" fallback logged).
   - I9's `$Installed` (around line 165) isn't limited to this run; check
     the 1.2.1 folder's `CreationTime` against `$script:RunStart` or match
     the install event.
   - Optional: T1 asserts no "was disabled" warning on install.
   Then Contesta runs the unit suite (command in KNOWLEDGE.md). The
   integration changes need a lab run only when the human asks.

## Done but unverified

- The 32-bit relaunch's exit 3010 is tested with mocks only.
- PaulBlart's question whether Event Viewer's User field reliably records
  the writing account (GUIDE.md could then say so). Not blocking.

## Later

- D15 option B: pin the NuGet provider DLL (2.8.5.208, SHA256 DE2EBFE0...EFC4A,
  Microsoft signer 98ED99A6...DF26, both confirmed on a fresh lab download).
- Pshelly's notes outside scope: `Uninstall-OZOProvider` can write the payload
  manifest without a reparse check (admin-only to exploit); a junction inside
  the provider folder isn't guarded (admin-only). PaulBlart's call.
- The script's `:699` says "it will be deleted by a later run" while `:685`
  and `:1308` say "a later run will try again" (Commela, minor).
- README "Running the tests": the integration line could use the full
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File` form and say it
  needs Windows PowerShell 5.1 and a matching `-LabComputerName` (Commela,
  minor; the text isn't wrong).

## Open questions

None.
