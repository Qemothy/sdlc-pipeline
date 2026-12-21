---
name: sdlc-orchestrate
description: Use when a human names a batch of tickets to drive through the pipeline.
disable-model-invocation: true
---

# Orchestrate

Turn the ticket ids the human named ("develop 28 29 32") into ready-to-merge
PRs. No ids: stop and ask; never infer a batch. You write no product code, never
merge, and reach providers only through `.agents/pipeline/bin/sdlc <capability>
<verb>`.

The batch is a forest of simple chains: roots run in parallel, a dependent
stacks on its single parent once the parent verifies ready.

## Plan

One ticket: go to **Baseline**. Several: launch the `batch-dependency-resolver` subagent with the
ids; it writes `.agent/batch-plan.json`. Then:

```sh
bash .agents/pipeline/scripts/validate-batch-plan.sh .agent/batch-plan.json
```

Exit `1`: launch nothing, report every `REFUSE` line. Exit `2`: tooling failure,
stop. Also refuse an unreadable ticket or one with a live run (`.agent/<id>/run.json`
says `status: "running"`, or `.agent/<id>/pid` alive). Epics are never batch
members; a skipped node's chain does not launch. Claim each `run` node just
before launch with `sdlc tickets claim <id>` when supported; else the local
`run.json` / `session-id` is the claim.

## Baseline

Before launching any implementer, make sure the main checkout is at the batch
base (`origin/<baseBranch>` — fetch/update it if needed; `baseline.sh` refuses
a mismatched HEAD), then run the unit baseline **once** in the main checkout:

```sh
bash .agents/pipeline/scripts/baseline.sh
```

It runs `commands.unit` at `HEAD` and writes `.agent/baseline.json` and
`.agent/evidence/baseline.log`. If it exits non-zero, **launch nothing**:
report the pre-existing failure and stop the batch before any implementer is
blamed for it. Stacked children build on a verified-ready parent that already
passed `sdlc-test` and `handoff.sh --check`, so no second baseline run is
needed for them.

## Schedule

Launch in the plan's `order`, at most `AGENT_CONCURRENCY` (default 3)
`implementer` subagents in flight at once. A subagent run is finished when its
`<background-result kind="subagent">` notification arrives. Do **not** sleep or
poll while subagents are running; after launching a wave, briefly tell the user
what you launched and end your turn to wait for completion notifications. A
parent is **verified ready** only when its `implementer` subagent has finished,
its worktree `run.json` says `ready`, and `handoff.sh <parent> --check` passes
inside its worktree.

## Launch

Commit the pipeline, manifest and adapters first: a worktree checks out the
committed base, not your working tree.

1. Resolve the configured base branch once from `.agents/sdlc.json` (never read
   `core-defaults.json` directly), then prepare the isolated worktree and the
   `sdlc-agent` run record (`run.json`):

```sh
BASE_BRANCH="$(.agents/pipeline/bin/sdlc config get .baseBranch main)"
bash .agents/pipeline/scripts/launch-ticket.sh <id> "<title>" [<base>] [<dependsOn-csv>]
```

Omit `<base>` for root tickets (defaults to `origin/$BASE_BRANCH`, or `$BASE_BRANCH`
when no remote tracking ref exists). The script refuses a live run, archives any
previous attempt, creates an isolated git worktree at `<base>`, initializes
submodules, and records `worktree-path` and `run.json`.

2. Spawn the `implementer` **as a subagent** (`subagent` tool,
`agent: "implementer"`) — never as a detached standalone `opencode run`
session. Immediately record the returned `sessionID`:

```sh
bash .agents/pipeline/scripts/launch-ticket.sh --session <id> <sessionID>
```

Root prompt (base `origin/<baseBranch>`, worktree `<worktree>`, baseline SHA `<sha>` from `.agent/baseline.json`):

```text
Ticket <id>: <title>. Worktree: <worktree>. Base: origin/<baseBranch>. Baseline: green@<sha> (verified by sdlc-agent; do not re-run baseline.sh). Work exclusively inside <worktree>. Load sdlc-intake and follow the pipeline in AGENTS.md. Artifacts in .agent/<id>/. Stop at a ready-to-merge PR. Do not merge.
```

A dependent stacks on the parent's head. If the parent already merged, launch
the child as a root.

```sh
PARENT_DIR=$(cat "$REPO/.agent/<parent>/worktree-path")
(cd "$PARENT_DIR" && bash .agents/pipeline/scripts/handoff.sh <parent> --check)
base_branch=$(jq -r '.branch' "$PARENT_DIR/.agent/<parent>/run.json")
base_head=$(jq -r '.head' "$PARENT_DIR/.agent/<parent>/run.json")
```

```text
Ticket <child>: <title>. Worktree: <worktree>. Predecessor: {"issue":"<parent>","branch":"<base_branch>","head":"<base_head>","handoff":"pass","verifiedAt":"<UTC>"}. Base: <base_branch>@<base_head>. Baseline: verified by parent handoff (do not re-run baseline.sh). Work exclusively inside <worktree>. Load sdlc-intake and follow the pipeline in AGENTS.md. Artifacts in .agent/<child>/. Stop at a ready-to-merge PR. Do not merge.
```

## Monitor

React to each `<background-result kind="subagent">` notification as implementers
finish. For each finished node, inspect its worktree's `run.json` and
`reports/gates.json`, run `(cd "$WDIR" && bash .agents/pipeline/scripts/handoff.sh <id> --check)`
when `run.json` says `ready`, and check `sdlc codehost pr view <pr> --json` for
ready nodes.

| Outcome | Action |
|---|---|
| ready and verifies | `finish-ticket.sh <id>`, then launch eligible children |
| blocked | stop its chain, abort live descendants, report the first actionable line |
| finished without status, or ready no longer verifies | demote the PR to draft, abort its chain |
| PR closed unmerged, or `mergeable: conflicting` after a parent merged | abort its chain |
| parent PR `merged` | `sdlc codehost pr retarget <child-pr> --base <baseBranch>` for each open child; record the new base in its `run.json` |

Only a graph failure (failed claim, guards refusing the plan, two agents on one
ticket) stops the whole batch; then abort every live run, report unlaunched
nodes as `skipped`, and a ready PR on a rejected base as `orphaned`.

## Abort

```sh
bash .agents/pipeline/scripts/abort-run.sh <id> "<reason>"
```

It interrupts the subagent session (and stops any legacy detached process tree),
releases/tears down its preview, then records `aborted`, keeping worktree,
branch and evidence. Never hand-kill. Stop launching that node's descendants;
independent chains continue. Never auto-retry a blocked or aborted run.

## Resume

The human re-names the batch; recompute the plan, then per ticket:

- `done` (merged) or verified ready (`handoff.sh <id> --check` passes): skip and
  report; children launch from its head. Never rerun a ready node.
- `blocked` / `aborted`: refuse until the human resets it (closes the draft PR,
  deletes `sdlc/<id>-*`, removes `.agent/<id>/run.json`, `session-id`, and
  `pid` if present, plus the claim).
- `running` (or live pid): refuse.

## Evidence and report

A ready node is a claim: open its `reports/smoke.md` and display every
screenshot it names with the `read` tool, in AC order, mobile beside desktop,
captioned actor · path · outcome. A missing file is a broken claim: report it and
demote the PR to draft.

Only a human merges, through the codehost UI, parents before children, each with
a merge commit; never close a ticket or merge an `sdlc/*` branch locally.

End with refusals and skips, then:

| # | Status | PR | Preview | Depends on | Merge after | Blocker |
| --- | --- | --- | --- | --- | --- | --- |

then the merge order, one `## Evidence — #<id> <title>` block per ready node,
and the subagent's final output (or last 20 lines of `run.log` if present) for
any run that died or was aborted.
