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

- [ ] **M1: Understand the project**: onboarding read done 2026-12-04;
  open questions in STATUS.md answered by the human. Plan: [plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md](plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md), section (a)
- [ ] **M2: Initial code review**: Pshelly's review, grouped must fix / should
  fix / consider. Plan section (b)
- [ ] **M3: Comments and documentation pass with Commela**: plan section (c)
- [ ] **M4: Automated test suite (CRITICAL, missing)**: plan section (d)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-windows-event-log-provider-setup-onboarding-plan-1.md` | Draft | Written by Pshelly 2026-12-04; awaiting the human's approval |
