# Status: resume here

Last handoff: 2026-12-12

**Latest release: v1.1.0** (2026-12-12, squash-merge `8b49fb7`,
https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/releases/tag/v1.1.0).
Not yet on the PowerShell Gallery. Release 1.1.0 (D10) was tested and
audited before the merge. The human's choices on the lab findings are D13 to D15
(Pshelly implemented them test first; PaulBlart's third read found nothing
critical, high or medium; Commela and Lawra updated the wording).

- **Integration run 3 on the AD lab client: 13 of 13 passed** (2026-12-12,
  [reviews/integration-run-3-2026-12-12.md](reviews/integration-run-3-2026-12-12.md)),
  on the committed files. Pshelly's F1/F2 test fixes work: I6 and I9 count
  only this run's events, and I10 records the retry. The AD lab VMs are Off.
- **Contesta's audit and official run (2026-12-12): green and sound.** Unit
  suite 222 passed, 0 failed on Windows PowerShell 5.1 (Pester 6.2.0);
  PSScriptAnalyzer 0 findings on 5.1 and 7.6.11; 18 of 19 mutants killed
  (IDs in LOG.md). Nothing blocks 1.1.0. Contesta is credited in README.md.

## Blocker

None.

## Next steps

1. **The human publishes 1.1.0** to the PowerShell Gallery with
   OZO-Publish-PowerShell 2.0.0; then the consultant verifies
   (`claude/knowledge/powershell-gallery-publishing.md`).
2. **Next cycle, for Pshelly** (Contesta's findings, all low, none blocking):
   - Mutant MO survived: add `@{ Version = "10.0.0.0" }` to the
     "does nothing when NuGet ... is installed" cases in the
     `Install-OZONuGetProvider (SF9)` Describe, `Tests/Unit/Functions.Tests.ps1`
     (catches a text comparison of versions at script line 1369).
   - I11 (`Tests/Integration/Provider.Integration.Tests.ps1:200`) only
     asserts exit 0; assert that the leftover folder was deleted (or the
     "couldn't be deleted" fallback logged).
   - I9's `$Installed` (`:165`) isn't limited to this run; check the 1.2.1
     folder's `CreationTime` against `$script:RunStart` or match the install
     event.
   - Optional: T1 asserts no "was disabled" warning on install.

## Done but unverified

- The 32-bit relaunch's exit 3010 is tested with mocks only.
- PaulBlart's question whether Event Viewer's User field reliably records
  the writing account (GUIDE.md could then say so). Not blocking.

## Later, not for 1.1.0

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
