# Plan

## Goal

Installing, updating and removing the provider each do exactly what they
say, report failures honestly, honour `-WhatIf`, and are covered by an
automated suite (unit tests on any machine; real install/remove on the lab
client VM). The embedded binaries can be traced to a reproducible build from
`ozo-messages.man`. Existing callers keep working (script name, `-Remove`,
provider name, GUID, event IDs and channel).

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Understand the project**: onboarding read done 2026-12-04;
  open questions answered by the human 2026-12-12 (D2 to D4). Plan: [plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md](plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md), section (a)
- [x] **M2: Initial code review**: Pshelly's review, grouped must fix / should
  fix / consider. Plan section (b). Done 2026-12-12:
  [reviews/m2-code-review-2026-12-12.md](reviews/m2-code-review-2026-12-12.md)
  and PaulBlart's [reviews/security-review-2026-12-12.md](reviews/security-review-2026-12-12.md);
  the human's choices are D6. The fixes are done with M4 (test first).
- [x] **M3: Comments and documentation pass with Commela** (done 2026-12-12; Lawra's licence pass too): plan section (c)
- [~] **M4: Automated test suite**: plan section (d). Fixes and suite done
  2026-12-12 by Pshelly (161 unit tests pass on 5.1, run by the consultant;
  PSScriptAnalyzer 0 findings). N1 hash pin added (180 tests). Integration run on
  the lab client 2026-12-12 found two script bugs; the D13-D15 fixes followed
  (222 unit tests pass), and integration run 2 passed 13 of 13. Pending: a lab
  rerun of the F1/F2-fixed integration tests and Contesta's audit
- [~] **M5: Release**: Lawra, `SECURITY.md` (done 2026-12-12), Contesta, `merge-release`,
  the human publishes, the consultant verifies. Plan section (e)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md` | **Selected** | Written by Pshelly 2026-12-04; approved by the human 2026-12-12 with amendments (D5) |
