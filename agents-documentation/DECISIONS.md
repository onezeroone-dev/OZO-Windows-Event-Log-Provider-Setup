# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agents-documentation and the CLAUDE.md
  pointer) is done on the existing `development` branch. Decided by the
  human, 2026-12-04.
- **Alternatives:** working on `main`; a new dedicated onboarding branch.
- **Why:** the human squash-merges feature work into `main`, and
  `development` is the project's existing working branch.
- **Revisit if:** the human merges `development` or asks for a different
  branch for the review and test work.
