# Status: resume here

Last handoff: 2026-12-12

**Version 1.1.0 is released and on the PowerShell Gallery** (2026-12-12),
signed and verified against the tag
(https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/releases/tag/v1.1.0).
All milestones in PLAN.md are done. After the release, a **test-only cycle**
on `development` closed Contesta's low test gaps: mutant MO is now killed,
T1 checks for no "was disabled" warning, and I9 and I11 assert more. Contesta's
official run: **green and sound**, 223 unit tests passed, 0 failed on Windows
PowerShell 5.1; PSScriptAnalyzer 0 findings on 5.1 and 7 (details and mutant
IDs in LOG.md). The script didn't change, so no release is needed; the test
changes ship with the next merge. The AD lab VMs are Off.

## Blocker

None.

## Next steps

1. **Nothing is due in this repo.** Work moves to the next OZO Systems
   Automation Windows script (global STATUS, next step 1); ask the human
   which.
2. **When the human asks for a lab run** (or before the next release), run
   the integration suite on the AD lab client to exercise the new I9 and I11
   assertions. Follow the precondition in KNOWLEDGE.md first (move OZOLogger
   aside, and the NuGet provider to exercise that path), or I9 fails. Also
   settle KNOWLEDGE.md's Inferred note on the per-user NuGet copy.

## Done but unverified

- I9 (requires this run's install event), I11 (leftover deleted or the
  fallback warning logged; the nothing-to-remove branch asserts its 4100
  event) and the runner's precondition help: parse and lint clean and read by
  Contesta, but **never run**. I11's nothing-to-remove branch has never been
  taken on the lab.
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
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File` form, say it
  needs Windows PowerShell 5.1 and a matching `-LabComputerName`, and mention
  the OZOLogger precondition (Commela, minor; the text isn't wrong).
- The fake `Get-PackageProvider` returns `Version` as a string, the real one
  a FourPartVersion; the script handles both (Contesta, note only).

## Open questions

None.
