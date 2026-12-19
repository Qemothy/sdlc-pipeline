---
name: sdlc-review
description: Use when the diff is green and needs a cold review by other model families.
disable-model-invocation: true
---

# Review

> Stage addendum: if `docs/agents/stages/review.md` exists, read it before acting; it owns repo-specific rules for this stage.

Deep stage, after `check`, `test`, `security` and `adversarial` are green.
Every configured reviewer family (`.models.reviewers` / `.models.reviewerList`
in resolved config; at least `.models.minReviewers`, default 2) reads the same
frozen diff cold, each in its own session. `agents/reviewer.md` owns the report
template, severities, independence and read-only rules; `review-round.sh` owns
the round budget and its modes (run it without arguments for usage).

## Open the round

Freeze the head: no commit, amend, rebase or tree edit lands until every
configured family report exists. Then open the round and build the package:

```sh
HEAD=$(git rev-parse HEAD)
bash .agents/pipeline/scripts/review-round.sh start <issue> "$HEAD"
bash .agents/pipeline/scripts/review-package.sh <issue> "$HEAD"
jq '.rounds[-1] | {round, base, head}' .agent/<issue>/reviews.json
```

The package diffs against the predecessor's head for a stacked ticket, else the
merge-base with the default branch. Set `run.json.head` to `$HEAD`.

Round 3 needs `--fix-verify`; rounds 4+ need `--extend --reason <text>
--resolves <family:id>=<commit>` for every blocking finding recorded by
`review-round.sh close … fail --blocking <family:id>=<paths>` (family names
are the configured reviewer names). Past `.gates.reviewRounds` the run is
blocked.

## Dispatch

One subagent per configured family — `.agents/pipeline/bin/sdlc config resolve`
lists them at `.models.reviewerList` as `{name, model}`; the rendered agents
are `reviewer-<name>` (from `sdlc render-agents`). Dispatch all configured
families in one block. Never dispatch a family twice at one head; a new opinion
is a new round at a new head. Pass `sessionID` only when a tool result returned
that exact id. Never ask a reviewer to reassess: fix or rebut.

Prompt (replace the placeholders):

```text
Ticket #<issue>. Round: <round>. Base: <base sha>. Head: <head sha>.
Package: .agent/<issue>/review-package.md (diff also in review.diff).
Context: .agent/<issue>/intake.md, plan.md, reports/test.md, reports/adversarial.md.
Spec: <pointers from intake.md>. Standards: AGENTS.md and the manifest docs paths.
Report: .agent/<issue>/reports/review-<family>.md
```

Wait for all configured families; do not aggregate, fix or stamp while one
runs. A reviewer that ends without a report or hits its step cap is
**stalled**: interrupt it
(`opencode api POST /api/session/<id>/interrupt`), record `stalled`, and
re-dispatch that family alone with `review-round.sh start <issue> <head> --retry
<family>`. Two stalls for one family: record the gap and put the round to the
human. A stall is never a silent pass.

## Aggregate

Write `.agent/<issue>/reports/review.md`:

1. Round table from `reviews.json` with one column per configured reviewer
   family (Round | Head | <families>); never claim a pass a report does not
   name.
2. Re-run each blocking Repro at the frozen head; one that no longer reproduces
   is withdrawn. Record recurring false positives with `scripts/gotchas.sh`.
3. Dedupe by `file:line` + substance within an axis; keep the harshest
   severity; never rerank `spec` against `standards`.
4. Every blocking finding is fixed or rebutted in the PR with evidence. Intent
   disagreements go to `## Review disagreements` for the human.
5. A source fix moves the head: close the round `fail`, then open the next round
   at the new head for all configured families.

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> review pass \
  --artifact .agent/<issue>/reports/review.md
```

`gate.sh` runs `verify-reviews.sh` and closes the round; it refuses `pass` unless
every configured family's report names the round and head and only a
non-source delta follows.
