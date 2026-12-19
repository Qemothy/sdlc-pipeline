---
name: sdlc-review
description: Use when the diff is green and needs a cold review by other model families.
disable-model-invocation: true
---

# Review

Deep stage, after `check`, `test`, `security` and `adversarial` are green. Three
reviewers read the same diff cold, in their own sessions, so no reviewer inherits
the implementer's reasoning.

## Freeze the head

Dispatch reviews against a frozen head, never a moving tree:

```sh
HEAD=$(git rev-parse HEAD)
base="$(jq -r '.head // empty' .agent/<issue>/predecessor.json 2>/dev/null || true)"
[ -n "$base" ] || base="$(git merge-base "$(.agents/pipeline/bin/sdlc config get .baseBranch main | sed 's/^/origin\//')" "$HEAD")"
git diff "$base".."$HEAD" > .agent/<issue>/review.diff
```

A stacked ticket reviews against its predecessor's head, not `main`: the
parent's work belongs to the parent's review, and a diff that carries it invites
findings the ticket cannot fix. Set `run.json.head` to that sha. No commit,
amend, rebase or working-tree edit lands until all three reports exist.
Reviewers read `review.diff` / `review-package.md`; the working tree is not the
review subject. Post-pass deltas and rebases follow `contracts/deltas.md` — the
verifier classifies them itself.

## Round ledger

The implementer opens the round before dispatching anything; a reviewer is
read-only and never runs this step.

```sh
bash .agents/pipeline/scripts/review-round.sh start <issue> "$(git rev-parse HEAD)"
```

It records the round, prints its number, and refuses a second round at a head
that is already open or certified. If one family failed or timed out, re-dispatch
only that family with `--retry <family>`; do not open a second round at the same
head. `verify-reviews.sh` reads this ledger, so a round that was never opened
cannot be stamped. The round's base and head for the reviewer prompt:

**Budget.** Rounds 1 and 2 are ordinary. Round 3 exists only to verify round 2's
blocking fixes, so it starts with `--fix-verify` and only after round 2 closed
`fail`. Rounds 4 and 5 are **convergent extensions**: a failed round records its
blocking findings, the fix lands, and the extension starts with `--extend
--reason <text> --resolves <family:id>=<commit>` for every one of them
(`review-round.sh close … fail --blocking <family:id>=<paths>`). The script
accepts an extension only when the new head descends from the reviewed one, each
resolved commit is inside `prevHead..head`, the delta since the reviewed head is
fix-only (the findings' files, tests and docs), and the blocking count did not
grow between rounds. Past five rounds the run is blocked; a human decides next.
Before each new round the previous round's reports move to
`reports/rounds/round-<n>/`, so no round erases the evidence it answers.

Do not open a new round after a pass for a docs-only delta, a test-only delta,
or a clean rebase (`contracts/deltas.md`). Only a source change reopens
review.

```sh
jq '.rounds[-1] | {round, base, head}' .agent/<issue>/reviews.json
```

## Review package

Build the package at the frozen head before dispatching:

```sh
bash .agents/pipeline/scripts/review-package.sh <issue> "$HEAD"
```

It writes `review-package.md` (commit list with full messages, diff stat, diff)
and `review.diff`. Reviewers read the package instead of the working tree.

## Dispatch

Issue **exactly one** subagent per reviewer family, all three in the same block
so they run concurrently:

- `reviewer-glm`
- `reviewer-haiku`
- `reviewer-qwen`

The harness runs subagents in the background: "together" means one dispatch
block, not one foreground wait. Never dispatch a family twice for the same head;
the round ledger refuses it, and a duplicate overwrites the same report path and
leaves a session orphaned. A new opinion is a **new round at a new head** (see
Aggregate).

A re-dispatch is a fresh `subagent` call for one family with `agent` and the
prompt, nothing else. Pass `sessionID` only when a tool result returned that
exact id; a literal placeholder is not a session, and three invented ids in a
row is a stalled run. Never send a reviewer a follow-up asking it to reassess a
finding: fix it or rebut it in the PR with evidence, and let the report stand as
written.

**One independent family (qwen).** To keep at least one cold opinion, the qwen
family reads only the diff, the ticket and the spec — not the implementer's
`reports/test.md` or `reports/adversarial.md`. The other families read those
reports as *unverified claims to check*, never as evidence. No family re-runs
the full test suite; a reviewer that needs a check runs the one-line repro.

Same prompt to each, replacing `<family>` and `<head>`:

```text
Review the diff for ticket #<issue>.
Round: <round>. Base: <diff base sha>. Head: <head sha>.
Diff: .agent/<issue>/review.diff — read this file; do not review the working tree.
Read: .agent/<issue>/review-package.md (diff, commit list, diff stat),
.agent/<issue>/intake.md, plan.md. Treat reports/test.md and
reports/adversarial.md as unverified claims — for the qwen family, do not read
them at all. Do not run the full test suite; use a one-line repro when needed.
Spec: <pointers from intake.md>. Standards: AGENTS.md and the project's docs/ADRs (from the manifest docs paths).
The spec says what the software must do, not every input it will meet. When it
is silent, that silence is the ruling: record the gap under `Declined to judge`
and judge by what a reasonable user would expect.
The head is frozen. If `git rev-parse HEAD` is not <head sha>, stop and report
"head moved" instead of reviewing.
Read-only: do not mutate the working tree, index, HEAD or branch state. Do not
dispatch subagents.
Write .agent/<issue>/reports/review-<family>.md using the template in sdlc-review,
with **Round:** <round> and **Head:** <head sha>.
Do not edit code.
```

The report is the deliverable: a review that runs out of evidence writes the
report and records the gap; it does not keep searching.

Wait for all three results. A dispatched review is a gate dependency: do not
aggregate, fix, stamp the gate or end the run while a reviewer session runs.

A reviewer is **stalled** when its session ends without a report, or it reaches
its step cap still searching. Do not wait on it: interrupt the session, then
recover the round.

```sh
opencode api POST /api/session/<session-id>/interrupt
```

Record `stalled` for that family in the round table, then re-dispatch only that
family at the same head with
`review-round.sh start <issue> <head> --retry <family>`. A stalled family has no
report naming the head, so it is missing, not a duplicate. Two stalls for one
family in a round: drop the family, record the gap, and put the round to the
human. A stalled family never becomes a silent pass.

## Template (each reviewer writes this)

```markdown
**Reviewer:** <family>  **Status:** pass | fail
**Round:** <round>
**Head:** <full sha>

## Findings
| # | Axis | Severity | Origin | File:line | Why it fails | Repro | Fix |
|---|------|----------|--------|-----------|--------------|-------|-----|

## AC conformance
| AC | Evidence in the diff | Verdict |
|----|----------------------|---------|

## Declined to judge
- <behaviour considered and set aside>: <why it is outside the ticket/spec>
<!-- Empty means none. Nothing set aside may be dropped silently. -->

## Simplification
- <behaviour-preserving reduction, with the interface it deepens>
```

Severities: `blocking` (wrong behaviour, security, tenancy, broken AC),
`should-fix` (maintainability, missing test), `nit` (style). Axis is `spec` or
`standards`. A reviewer that finds nothing says so explicitly; silence is not a
pass. **Repro** on a blocking row is a one-line command or exact code path a
human can re-run; `verify-reviews.sh` refuses a blocking row with an empty
Repro (use `-` only on non-blocking rows). Each "safe because" claim names its
one load-bearing fact and whether it was read, typed, or run.

**After three failed fix rounds** the implementer hands the ticket to a fresh
session on the stronger implementer model instead of round four with the same
reasoning; record the escalation in `implement.md`.

Origin is `regression` when this diff introduces the defect, and `pre-existing`
when the base already has it. A pre-existing finding is recorded but does not
block this ticket; it becomes a follow-up issue unless this diff touches the same
code.

Before recording a finding, check it against the callers, guards and tests that
reach the changed code, and drop it if they rule it out. Zero findings is a valid
result; do not invent one.

## Standards baseline

On the Standards axis, check the repo's documented rules first (`AGENTS.md`,
specs, ADRs), then the Fowler smell baseline: Mysterious Name, Duplicated Code,
Feature Envy, Data Clumps, Primitive Obsession, Repeated Switches, Shotgun
Surgery, Divergent Change, Speculative Generality, Message Chains, Middle Man,
Refused Bequest. Each smell is a labelled judgement call, never a hard
violation; a documented repo rule overrides it; skip anything the tooling
already enforces.

**Refactor test.** Count the concepts a reader must hold before and after the
change. A refactor that leaves the count unchanged moves complexity rather than
removing it: report it as `should-fix` and name the remedy that removes a branch,
a mode or a layer.

**Blocking standards findings.** Treat these as `blocking` when this diff
introduces or leaves them in a path it touches: an unreferenced production
module; a replaced path kept beside its replacement without a documented external
consumer; duplicated production middleware/response parsers/clients; copy-pasted
test transport where shared scaffolding exists; or a deterministic interaction
guard for changed pending/in-place/shell-first behaviour that exists only
locally instead of in CI or a required preview check. Fix them in the diff, or
link a named follow-up issue before handoff.

## Aggregate

Write `.agent/<issue>/reports/review.md`. Each blocking finding's Repro command
is re-run at the frozen head; a finding that no longer reproduces is recorded
as withdrawn. Keep a ledger of recurring false-positive patterns in
`docs/agents/gotchas.md` via `scripts/gotchas.sh` so reviewers stop repeating
them:

1. Record the round table first — use the round numbers from
   `.agent/<issue>/reviews.json`; never claim a pass a report does not name:

   | Round | Head | GLM | HAIKU | Qwen |
   |-------|------|-----|------|------|

2. Dedupe findings by `file:line` + substance **within an axis**; keep the
   harshest severity. Keep `spec` and `standards` findings separate — do not
   rerank one axis against the other.
3. **Any blocking finding from any reviewer must be fixed, or rebutted in the
   PR with evidence.** Do not average three opinions into one.
4. Reviewers see the diff cold; the implementer sees the whole plan. When they
   disagree on intent, put both positions in `## Review disagreements` for the
   human — do not silently pick one.
5. Apply only **behaviour-preserving** simplifications. Any fix that changes
   source moves the head: the round is stale, so re-dispatch **all three**
   families at the new head as a new round (see Budget). A source commit after
   a `fail` round must open the next round at its own head; without one the
   gate refuses the delta. A docs/evidence-only or test-only commit may follow
   a passed round without a new review (re-run only the affected test tier for
   a test-only delta); a clean rebase is carried with
   `review-round.sh rebase`.

Verify the reports against the head before stamping the gate:

```sh
bash .agents/pipeline/scripts/verify-reviews.sh <issue> "$(git rev-parse HEAD)"
bash .agents/pipeline/scripts/gate.sh <issue> review pass \
  --artifact .agent/<issue>/reports/review.md
```

The gate script refuses `pass` unless the round ledger names the current head
and all three reports name that round and head.

## Gate

`pass` requires `verify-reviews.sh` to exit 0 at `run.json.head` (a round head
older than the final head is accepted only for a docs/evidence-only delta),
every blocking finding resolved or rebutted, and the post-fix diff green on its
affected tier.
