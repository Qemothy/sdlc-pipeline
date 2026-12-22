# Delta discipline (single owner)

This file is the one place the delta rules live. Skills reference it instead of
restating it; `scripts/delta-classify.sh` is the enforcement.

After a gate certifies a head, a later commit is classified by the resolved
path classes (`paths.docs`, `paths.tests`, `paths.testsConfig` from core +
selected stack packs + manifest override — never hardcoded extensions):

| Delta | What changed | What must re-run |
|---|---|---|
| `none` | same tree | nothing |
| `docs-only` | configured docs/evidence/markdown paths only | nothing; stamps and the review round carry forward |
| `test-only` | configured test and test-config paths plus docs/evidence | only the affected test tier at the new head, recorded with `evidence.sh --category <cat> --command-id <id>`; no new review round after a pass; no re-run of build/audit or deep stages |
| `source` | any product source file | the full gate again; a review pass is reopened by a new round at the new head. On the final complexity round an open/failed round's fix batch may pass check + test at the new head (recorded as `fixedHead`); after that head only non-source deltas may follow |

Rules that follow from the table:

- A pure rebase with the same source changes (test/docs adaptation allowed) is
  carried with `review-round.sh rebase <issue> <head> --reason <text>`. It does
  not open a round. A rebase whose conflict resolution changed source does.
- Never reset `reviews.json` or re-stamp a gate to make a delta pass.
- `verify-reviews.sh` and `verify-handoff.sh` re-classify the delta themselves;
  an agent's claim about the delta is not evidence.
- The review round is closed by `gate.sh <issue> review <status>`; the review
  gate refuses `pass` unless `verify-reviews.sh` exits 0 at the head.
- The round budget (`run.json.roundBudget`) is stamped at `sdlc-plan` from the
  immutable complexity and is not re-derived from later config changes.
