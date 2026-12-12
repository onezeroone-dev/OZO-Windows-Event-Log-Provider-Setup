# Session log

Newest first. Use 3–6 lines per session.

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
