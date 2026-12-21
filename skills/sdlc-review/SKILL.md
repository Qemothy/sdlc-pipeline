---
name: sdlc-review
description: Use when the diff is green and needs a cold review by other model families.
disable-model-invocation: true
---

# Review

Deep stage, after `check`, `test` and every configured audit in `.audits` are green.
Every configured reviewer family (`.models.reviewerList`; at least
`.models.minReviewers`, default 2) reads the same frozen diff cold, each in its
own session. `agents/reviewer.md` owns the report template, severities,
independence and read-only rules; `review-round.sh` owns round modes and budget
(run it with no arguments for usage).

## Open the round

Freeze the head: no commit, amend, rebase or tree edit until every configured
family report exists. Then:

```sh
HEAD=$(git rev-parse HEAD)
bash .agents/pipeline/scripts/review-round.sh start <issue> "$HEAD"
bash .agents/pipeline/scripts/review-package.sh <issue> "$HEAD"
jq '.rounds[-1] | {round, base, head}' .agent/<issue>/reviews.json
```

The package diffs against the predecessor's head for a stacked ticket, else the
merge-base with the default branch. On a Round 3 `--fix-verify` or Rounds 4+
`--extend` round, `review-package.sh` scopes `review-package.md` and
`review.diff` to `Mode: fix-verify` — the delta since the prior reviewed head
plus the prior round's blocking findings (pass `--full` only when a full
re-audit is explicitly required). Set `run.json.head` to `$HEAD`. Round 3
`--fix-verify`; later rounds `--extend --reason … --resolves
<family:id>=<commit>`; close a fail with `--blocking <family:id>=<paths>`.

## Dispatch

One subagent per family: `.agents/pipeline/bin/sdlc config resolve` lists
`{name, model}` at `.models.reviewerList`; rendered agents are `reviewer-<name>`.
Dispatch all configured families in one block. Never dispatch a family twice at
one head; a new opinion is a new round at a new head. Pass `sessionID` only
when a tool result returned that exact id. Never ask a reviewer to reassess: fix
or rebut.

Prompt (replace placeholders):

```text
Ticket #<issue>. Round: <round>. Mode: <full | fix-verify>. Base: <base sha>. Head: <head sha>.
Package: .agent/<issue>/review-package.md (diff also in review.diff).
Context: .agent/<issue>/intake.md, plan.md, reports/test.md, and configured audit reports (`reports/<audit-id>.md`).
Spec: <pointers from intake.md>. Standards: AGENTS.md and the manifest docs paths.
Report: .agent/<issue>/reports/review-<family>.md
```

Wait for all families; do not aggregate, fix or stamp while one runs. A
reviewer that ends without a report or hits its step cap is **stalled**:
interrupt it (`opencode api POST /api/session/<id>/interrupt`), record
`stalled`, re-dispatch that family alone with `review-round.sh start <issue>
<head> --retry <family>`. Two stalls for one family: record the gap in
`review.md`; the round may continue only when the remaining reports meet
`.models.minReviewers`, otherwise put it to the human. A stall is never a
silent pass.

## Triage (arbiter)

Once the required reviewer family reports exist (at least `.models.minReviewers`
valid reports; all configured families were dispatched) — still on the frozen
head, before editing any code — dispatch `review-arbiter` once to filter noise
from real defects and verify blocking repros:

```text
Ticket #<issue>. Round: <round>. Mode: <full | fix-verify>. Base: <base sha>. Head: <head sha>.
Package: .agent/<issue>/review-package.md (diff also in review.diff).
Reports: .agent/<issue>/reports/review-<family>.md (all configured families).
Context: .agent/<issue>/intake.md.
Spec: <pointers from intake.md>. Standards: AGENTS.md and the manifest docs paths.
Output: .agent/<issue>/reports/review-triage.md
```

Wait for `review-arbiter` to finish. If it ends without a report or hits its
step cap, interrupt and retry once; a stall is never a silent pass.

## Aggregate

Read `.agent/<issue>/reports/review-triage.md` (you do not need to re-read raw
reviewer reports except to inspect a disputed item) and write
`.agent/<issue>/reports/review.md`:

1. Round table from `reviews.json`, one column per family (Round | Head |
   <families>); never claim a pass a report does not name.
2. Copy the arbiter's `## Action list (FIX)`, `## Downgraded`, `## Rejected`,
   and `## Signal-to-noise by family` tables into `review.md`.
3. Record recurring false positives from `## Rejected` with `scripts/gotchas.sh`.
4. Fix **only** items in `## Action list (FIX)`. Never edit source code or open
   a new review round for `DOWNGRADE` or `REJECT` items. Intent disagreements
   (including when a reviewer marked `fail` only on rejected items) go to
   `## Review disagreements` with the arbiter's evidence.
5. A source fix moves the head: close the round `fail` with `--blocking` for
   the confirmed `FIX` items, then open the next round at the new head for all
   configured families.

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> review pass \
  --artifact .agent/<issue>/reports/review.md
```

`gate.sh` runs `verify-reviews.sh` and closes the round. Reviewers are advisory
signal and cannot veto on rejected noise: `verify-reviews.sh` requires at least
`.models.minReviewers` valid configured-family reports for the round and head
(all configured families are dispatched; missing families are reported), and
accepts `pass` when `reports/review-triage.md` certifies the same round and head
with `**Verdict:** pass` and an empty `## Action list (FIX)` (logging any
overridden reviewer `fail` so it stays visible in `## Review disagreements`).
Without a triage report, every submitted family report must say
`**Status:** pass`. Only a non-source delta may follow the reviewed head.
