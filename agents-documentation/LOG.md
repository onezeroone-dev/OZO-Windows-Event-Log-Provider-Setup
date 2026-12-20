# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-19 (README credit: Claude only)

Agents: the consultant, Commela (README edit), Lawra (wording review).
- Acknowledgements in the root README now credits Claude (Anthropic) and Claude Code only,
  not individual agents (the human's decision; wording rules in Orchestrator
  `claude/agents/commela.md`). Contributors below stays the internal record.
- Documentation only; no tests run. Before a release, check the credit's versions
  ("Version N was" versus "and later") still match.

## 2026-12-12 (consultant: test-only cycle after 1.1.0, Contesta's audit)

- Agents: consultant (orchestrator-77; coordination, briefings, handoff), Pshelly (two jobs, entry below), Contesta (official run and audit).
- The human chose the test-only cycle before the next Windows script. No release: the script is unchanged.
- Contesta's official unit run (Git Bash, repo root: `env -u PSModulePath powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tests/Invoke-UnitTests.ps1`; Windows PowerShell 5.1.26100.9818, Pester 6.2.0): **223 passed, 0 failed, exit 0** (79.6 s); PSScriptAnalyzer 1.25.0: 0 findings on 5.1 and 7.6.11. Verdict: **green and sound**.
- Mutants (scratch copies, whole suite): **MO** (NuGet version compared as text, script line 1369) now **killed** by the 10.0.0.0 case alone (222/1). **MR** (`-WarnIfDisabled` on the install/update path, line 979) **killed** by T1, T12e and M14 (220/3).
- Contesta read I9 and I11 (not run): the event strings match the script exactly (lines 1508, 1064, 1590); I9's precondition is acceptable. Her follow-ups (precondition documented, count 223, I11 `Else` assertion) were done by Pshelly after her run; they touch only the integration file, runner help and docs.

## 2026-12-12 (Pshelly: test-only cycle, Contesta's low gaps)

- Agents: Pshelly. Only `Tests/` changed; the script is untouched; nothing committed; lab VMs not used.
- Unit: SF9 "does nothing when NuGet ... is installed" gains `10.0.0.0` (kills MO); T1 asserts no "was disabled" warning on a fresh install. Proven in scratch repo copies outside the repo: MO (`[String]` comparison) fails only the new 10.0.0.0 case; MR (`-WarnIfDisabled` on the install/update path) now fails T1 too (with T12e, M14). `-ScriptPath <MO copy>` runs only Script and ExitCode tests, so it can't show the Functions case (94 passed there).
- Integration (**not run**; parses, PSScriptAnalyzer 0 on 5.1 and 7): I9's "installed" now needs the manifest **and** this run's "Installed OZOLogger 1.2.1 for all users" event, and records the folder's CreationTime; a 1.2.1 not moved aside before the run fails unless the run warned. I11 asserts the leftover folder was deleted or the "couldn't be deleted" 4100 fallback was logged. Findings are written before the assertions.
- Unit suite on 5.1.26100: 223 passed, 0 failed, exit 0 (was 222). Not audited by Contesta.
- After Contesta's audit (green and sound): I11's nothing-to-remove branch now asserts this run's 4100 "Provider is not installed; nothing to remove." event (not run); I9's precondition (move OZOLogger, and optionally the NuGet provider, aside) is in KNOWLEDGE.md and the `Invoke-IntegrationTests.ps1` help; KNOWLEDGE.md count 223. Unit files untouched, so no rerun.

## 2026-12-12 (consultant: integration run 3, audit, release 1.1.0)

- Agents: consultant (orchestrator-77; coordination, version bump, merge-release, Gallery verification), Pshelly (integration run 3 on the AD lab, 13/13, F1/F2 proven), Contesta (audit, above), Commela (README credit for Contesta).
- Version bumped to 1.1.0 in PSScriptInfo and in File.Tests.ps1; the consultant's unit run after the bump: 222 passed, 0 failed.
- Squash-merged PR #3 into `main` as `8b49fb7`; released **v1.1.0** (immutable), https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/releases/tag/v1.1.0. `development` rebuilt from `main`.
- The human published 1.1.0 to the Gallery. Verified: `Packages(Id,Version)` 200; `ozo-publish-powershell.ps1 -VerifyOnly` "Verified"; independently, `Save-Script` 1.1.0 is Valid, signed by thumbprint `19427FB7...529D`, timestamped, and its bytes are the tag's `git archive` copy plus CRLF and the signature block.

## 2026-12-12 (Contesta: official run and test audit for 1.1.0)

- Agents: Contesta. Official unit run at `d192c68` (script SHA256 `69F658BC...`), from Git Bash in the repo: `env -u PSModulePath powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tests/Invoke-UnitTests.ps1`, Windows 11 10.0.26300, Windows PowerShell 5.1.26100.9818, Pester 6.2.0: **222 passed, 0 failed, 0 skipped, 0 not run, exit 0** (83.6 s). Four more unmutated runs of a scratch copy, three of them in parallel, also passed 222/0. PSScriptAnalyzer 1.25.0 per KNOWLEDGE.md: 0 findings on 5.1 and on 7.6.11.
- Verdict: green and sound. The N1 tests (E11, M8, and the Functions tests) use a Valid, timestamped Sectigo signature with only the bytes changed, so the hash check is what fails. Integration file F1/F2 match run 3's evidence (not run by Contesta).
- Mutants (each in a scratch copy, whole suite in a child process; the working tree wasn't touched): MA hash check off: killed (E11, M8, M9 and 4 more). MB signature check off: killed (M5, M7, E9 and 5 more). MC disabled-channel warning before `sl`: killed (C3b, C3c). MD `Get-FileHash` back in `Get-OZOFileSha256`: killed (E12 by a real `-File -WhatIf` run, plus static and function tests). ME no `.old` clearing on the already-current path: killed (T12d). MF warning instead of quiet skip for a file still in use: killed (T12d). MG no retry: killed (T5c, T5d, T6c, T6d). MH retry without the wait: killed (T5c, T5d, T6c). MI NuGet failure exits 0: killed (M14, M14b, E13). MJ second `-Remove` ignores the leftover folder: killed (T6b, T6c, T6d, T6g, E15). MK `Remove-OZOProviderFolder` ignores `-WhatIf`: killed (W3b, static). ML reparse check off: killed (T6e, T6f, T6g). MM unreadable attributes fail open: killed (T6h). MN parent folder not checked: killed (T6f). MP NuGet install ignores `-WhatIf`: killed (function and static tests). MQ missing pinned file not reported: killed (one function test). MR disabled-channel warning on the install/update path: killed (T12e, M14, both incidentally). MS junction returns Done: killed (T6g). **MO NuGet version compared as text, not `[Version]`: survived** (low).
- Gaps, none release-blocking (for Pshelly): MO, a NuGet version such as `10.0.0.0` that would compare wrongly as text; I11 asserts only exit 0, although its name says the leftover folder is deleted; I9's "installed" flag isn't limited to this run (it relies on OZOLogger having been moved aside first). KNOWLEDGE.md still says the integration tests haven't been run.

## 2026-12-12 (consultant, takeover and D13-D15)

- Agents: consultant, Pshelly (four jobs), Commela (three passes), PaulBlart,
  Lawra
- The human chose D13 (lab findings), D14 (NuGet failure exit 1, second
  `-Remove`) and D15 (NuGet bootstrap HTTPS-only accepted; junction guard).
  Implemented test first; 222 unit tests pass, PSScriptAnalyzer clean;
  integration run 2 on the AD lab passed 13 of 13; F1/F2 test fixes await a
  lab rerun. No mutants this session (Contesta not yet called).

## 2026-12-12 (pre-release wording)

- Agents: Commela
- CHANGELOG 1.1.0 R2 line now ends "A registered provider is still
  unregistered". Script `.PARAMETER Remove` help, its `HelpMessage` and the
  README Parameters row mention the link/junction case. README *Messages*
  adds F3: PowerShell 5.1's own 4100 warnings during install, update or
  `-Remove` are expected (cause inferred, not confirmed).
- 222 unit tests pass on 5.1 (Commela's run, not audited); PSScriptAnalyzer 0.

## 2026-12-12 (integration-run-2 F1, F2)

- Agents: Pshelly (tests only)
- `$script:RunStart` in BeforeAll; I6, I8 (also affected) and I9 now search
  only this run's events (FilterHashtable StartTime). I10 records the failed
  folder-delete attempts (PowerShell/Operational 4100 `RemoveFileSystemItem*`,
  clustered by gaps over 1 s), so the 2-second retry is visible.
- Parse 0 errors (5.1), PSScriptAnalyzer clean, unit suite 222/0. Not yet run
  in the lab.

## 2026-12-12 (integration run 2)

- Agents: Pshelly
- AD lab client, 1.1.0 uncommitted (script SHA256 `EAC6DF5C...`): 13 of 13 integration tests passed (exit 0; Pshelly's run, not audited). With OZOLogger and NuGet moved aside first: the script installed NuGet itself, then OZOLogger 1.2.1; I5 `-WhatIf` exit 0 with OZOLogger installed; I6 warning stored; `.old` cleared on the already-current path; the 2 s retry ran 3 times and worked once; the second `-Remove` deleted the leftover folder. Manual R2 junction check passed.
- NuGet 2.8.5.208 fetched in the lab matches PaulBlart's SHA256 and Microsoft thumbprint. Client restored (provider 1.0.1, OZOLogger 1.1.0 and 1.2.1, NuGet); VMs off.
- Finding F1 (tests, not changed): I9 and I6 search the log without a time filter, so stale events can satisfy them. Details: `reviews/integration-run-2-2026-12-12.md`. Not committed.

## 2026-12-12 (D15, SECURITY.md)

- Lawra: SECURITY.md's NuGet bullet now says the script itself installs the
  NuGet provider for all users when it's missing, with HTTPS as its only
  protection (no signature or hash check, D15 R1), and that the script exits
  with 1 when the install fails (D14). The rest of SECURITY.md was checked
  against 1.1.0 and is still accurate. The consultant aligned its wording
  with Commela's D15 sentence.

## 2026-12-12 (D15 wording)

- Agents: Commela
- NuGet sentence in the script `.DESCRIPTION`, README and CHANGELOG now reads "over HTTPS, as it does the first time `Install-Module` is used on a computer; unlike OZOLogger, its signature and hash aren't checked" (the old "pinned signature" hinted that some signature check happens); "If that fails" made "If installing it fails". `Remove-OZOProviderFolder` help clarified; its link/junction warning now ends "if you delete it by hand, delete only the link, not the folder it points to". New CHANGELOG 1.1.0 Fixed line and README *What -Remove deletes* paragraph for the R2 guard. Install-OZONuGetProvider and Install-OZOLoggerModule help needed no change.
- Matchers ("link or junction", "<path> is a link or junction") unchanged. 222 unit tests pass on 5.1 (Commela's run, not audited, exit 0); PSScriptAnalyzer 0 findings on 5.1. Not committed.

## 2026-12-12 (D15)

- Agents: Pshelly
- R2, test first (T6e-T6h failed on the old code, then passed): `Remove-OZOProviderFolder` deletes nothing when the provider folder or `One Zero One` is a link or junction, or its attributes can't be read; it logs a warning and returns Warned, so the exit code stays 0, as for any folder it couldn't delete. T5d now matches the warning text instead of Id 1001 (shown to bite with a mutant).
- R1 wording: the script's description and two function helps, README, CHANGELOG and KNOWLEDGE.md now say the NuGet bootstrap is protected by HTTPS only.
- 222 unit tests pass on 5.1 (Pshelly's run, not audited); PSScriptAnalyzer 0 findings on 5.1 and 7. Not committed.

## 2026-12-12 (D13/D14 wording)

- Agents: Commela
- Wording pass on D13/D14: NuGet warning shortened, command now ends with `;` (harmless if copied) instead of a sentence period; script `.DESCRIPTION`, `-Remove` help and HelpMessage, `Remove-OZOProviderFolder` and `Uninstall-OZOProvider` help reworded; CHANGELOG 1.1.0 tightened; README covers NuGet (description, prerequisites, upgrading, exit codes), `.old` clearing, the retry and the second `-Remove`. GUIDE.md needed no change.
- 218 unit tests pass on 5.1 (Commela's run, not audited); PSScriptAnalyzer 0 findings on 5.1. No test matcher changed. Not committed.

## 2026-12-12 (D14)

- Agents: Pshelly
- Implemented D14, test first (8 new or changed tests failed on the D13 code, then passed): a NuGet provider that can't be installed now exits 1 (the event log provider is already registered and its channel set up); a second `-Remove` deletes a provider folder an earlier `-Remove` left (`Remove-OZOProviderFolder`, shared, behind `ShouldProcess`, same retry), and the warning now says to run `-Remove` again later.
- 218 unit tests pass on 5.1 (Pshelly's run, not audited); PSScriptAnalyzer 0 findings on 5.1 and 7. Help, CHANGELOG 1.1.0, KNOWLEDGE.md and integration test I11 updated; README and GUIDE left for Commela. Not committed.
## 2026-12-12 (D13 fixes)

- Agents: Pshelly
- Implemented D13, test first (29 new or reworded tests failed on the old logic, then passed): I6 warning after `sl`; `Get-OZOFileSha256` replaces `Get-FileHash` (I5, plus a real `-File -WhatIf` run with OZOLogger installed); NuGet provider installed for all users when missing, with its own warning (SF9); `.old` leftovers cleared on every run, warning reworded; `-Remove` retries the folder delete once after 2 seconds.
- 212 unit tests pass on 5.1 (Pshelly's run, not audited); PSScriptAnalyzer 0 findings on 5.1 and 7. CHANGELOG 1.1.0 and KNOWLEDGE.md updated; integration tests I5, I6, I9 (and I7b, I10) to rerun in the lab. Not committed.

## 2026-12-12 (later)

- Agents: consultant, PaulBlart, Commela, Lawra, Pshelly
- Version 1.1.0 decided (D10). PaulBlart's second read: no critical or high; N1 hash pin adopted (D11). Commela's docs pass; Lawra's SECURITY.md and GPL-2.0-only header; screenshot kept (D12).
- Pshelly added the OZOLogger SHA256 pin and leftover cleanup: 180 unit tests pass on 5.1 (consultant's run).
- Integration run on the AD lab client: two script bugs (I5 `-WhatIf` with Get-FileHash, I6 warning lost) and a NuGet bootstrap failure; all lab questions answered (DLL mapped by the service, `um` cleans the registry, `sl /e:true /ms:` works).

## 2026-12-12

- Agents: consultant, Pshelly, PaulBlart, Linny
- The human answered the onboarding questions (D2-D4) and approved the plan with a release milestone (D5).
- Pshelly's M2 review (8 must fix confirmed by repro), PaulBlart's security read (no critical or high), Linny's checks from the workstation (lab VMs off); the human chose fixes and behaviour (D6, D7, D8, D9).
- Pshelly rewrote the script into plain functions, fixed everything in scope and built the suite: 161 unit tests pass on 5.1 (consultant's run); integration tests written, not run.
- Turned on secret scanning and push protection for this repo (and, by the human's choice, every public OZO repo).

## 2026-12-04

- Agents: consultant, Pshelly
- Onboarded the project: created agents-documentation/ and the CLAUDE.md pointer; no code or project docs changed.
- Pshelly ran PSScriptAnalyzer (27 Warning, 4 Information), confirmed the embedded manifest matches `ozo-messages.man`, and verified that the `Compare-Object -eq $true` change check is always falsy.
- Recorded likely logic bugs (updates never detected, `-Remove` installs when absent, `-WhatIf` not honoured) and the missing test suite as critical.
- Left awaiting the human's approval of the plan.
