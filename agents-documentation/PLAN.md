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
- [x] **M4: Automated test suite**: plan section (d). Done 2026-12-12:
  Pshelly's fixes and suite (222 unit tests; PSScriptAnalyzer 0 findings);
  integration run 3 on the AD lab client 13 of 13
  ([reviews/integration-run-3-2026-12-12.md](reviews/integration-run-3-2026-12-12.md));
  Contesta's audit green and sound, 18 of 19 mutants killed (LOG.md)
- [x] **M5: Release**: plan section (e). Done 2026-12-12: v1.1.0 released on
  GitHub and published to the PowerShell Gallery by the human; the consultant
  verified the package against the tag and its signature (LOG.md)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md` | Done 2026-12-12 | Written by Pshelly 2026-12-04; approved by the human 2026-12-12 with amendments (D5) |
