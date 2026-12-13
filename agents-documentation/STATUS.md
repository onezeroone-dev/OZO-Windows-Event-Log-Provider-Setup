# Status: resume here

Last handoff: 2026-12-12

Release 1.1.0 (D10) is code-complete. The human's choices on the lab
findings are D13 to D15, and Pshelly implemented them test first: the
warning after `wevtutil sl`, SHA256 hashing without `Get-FileHash`, the script
installing the NuGet provider itself (exit 1 if that fails), `.old-<id>`
clearing on every run, a 2-second retry on `-Remove`, a second `-Remove`
deleting a leftover folder, and a link/junction guard on that delete.
PaulBlart's third read ([reviews/security-review-3-2026-12-12.md](reviews/security-review-3-2026-12-12.md))
found nothing critical, high or medium; the NuGet download is protected by
HTTPS only, accepted in D15. Commela and Lawra updated the wording,
README.md, CHANGELOG.md and SECURITY.md. **Unit suite: 222 passed, 0
failed on Windows PowerShell 5.1** (the agents' runs 2026-12-12, not
audited); PSScriptAnalyzer 0 findings on 5.1 and 7. **Integration run 2 on
the AD lab client: 13 of 13 passed** (2026-12-12,
[reviews/integration-run-2-2026-12-12.md](reviews/integration-run-2-2026-12-12.md)).
Afterwards Pshelly fixed findings F1 and F2 in the integration test file
(tests could pass on events from earlier runs); those fixed tests haven't run
on the lab yet. The AD lab VMs are Off.

## Blocker

None.

## Next steps

1. **Rerun the integration suite on the AD lab** to prove the F1/F2-fixed
   tests (the human asked for this, 2026-12-12). Brief a fresh Pshelly with
   the same steps as run 2 (its review file, sections 1, 5 and 6): coordinate
   first (`claude/labs/README.md`; check `.claims/` and host memory, the Linux
   lab VMs use about 16 GB), move OZOLogger and NuGet aside, run the whole file
   I1-I11 in one pass (`.\Tests\Invoke-IntegrationTests.ps1 -LabComputerName
   <client>` on the client), restore, shut the VMs down. Expect 13 of 13; I10
   should now record the retry attempts. Results go into a new section of
   `reviews/integration-run-2-2026-12-12.md` or a run-3 file. If a test
   fails, the cause is the test change unless shown otherwise; nobody edits
   the script without the human.
2. **Contesta's audit and official run**, once nobody is editing. Unit
   suite: from Git Bash in the repo, `env -u PSModulePath powershell.exe
   -NoProfile -ExecutionPolicy Bypass -File Tests/Invoke-UnitTests.ps1`;
   PSScriptAnalyzer per KNOWLEDGE.md. She checks the N1 tests (E11, M8) use
   a valid signature with the right thumbprint on wrong bytes, and the new
   D13-D15 tests (M11-M14b, E12-E15, T5c-T6h, W3b, W5, W6). Record her mutant
   IDs in LOG.md. Then credit her in README.md (Commela, with the
   Contributors list in agents-documentation/README.md).
3. **`merge-release`** as 1.1.0, then the human publishes with
   OZO-Publish-PowerShell 2.0.0 and the consultant verifies
   (`claude/knowledge/powershell-gallery-publishing.md`).

## Done but unverified

- The F1/F2 changes to `Tests/Integration/Provider.Integration.Tests.ps1`
  parse and pass PSScriptAnalyzer but haven't run on the lab (next step 1).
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

## Open questions

None.
