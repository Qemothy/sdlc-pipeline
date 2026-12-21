---
name: sdlc-implement
description: Use when a plan exists and code is about to change: build slice by slice with a test first.
disable-model-invocation: true
---

# Implement

Follow `.agent/<issue>/plan.md` in order, one slice at a time.

## Progress ledger

`.agent/<issue>/implement.md` is the resume point. Create it (template below)
**before slice 1** and append after each slice:

```text
Slice <n>: complete (commits <a7>..<b7>, fast gate green)
```

After a restart or compaction read the ledger and trust `git log` over memory;
never redo a `complete` slice.

## Start

In the worktree create branch `sdlc/<issue>-<short-slug>` from the prompt's
base (stacked `Base: <branch>@<head>`, keep an existing branch; root
`origin/<baseBranch>`) and set `run.json.branch`. Never rebase a stacked branch
onto the default branch while working. Do **not** run `baseline.sh` when
launched by the orchestrator — the orchestrator already verified a green
baseline before launching (and stacked children build on a verified-ready
parent). Only if invoked standalone without an orchestrator-verified baseline,
run `bash .agents/pipeline/scripts/baseline.sh <issue>`; a red baseline is
pre-existing: record `blocked` and hand it back. When the worktree has
`.runtime/env.sh`, `evidence.sh` and `sdlc check run` source it automatically;
source it yourself for direct fast-tier shell commands.

## Per slice

1. **Red.** Write the failing test(s) the plan names; run only those. A bug fix
   starts with a regression test that reproduces the report — if it will not
   fail, load `sdlc-debug`.
2. **Green.** Smallest implementation that passes; no drive-by refactor.
3. **Fast tier** from `sdlc-check`. Red ⇒ fix before committing.
4. **Commit.** Commit at green fast-tier boundaries with `#<issue>` in the
   message (body only when the *why* is not obvious). One commit per slice by
   default, or one commit grouping tightly coupled slices when the fast tier
   cannot go green until they land together (note grouped slices in
   `implement.md`).

For a bug fix, prove the regression test red by reverting the fix, then green.

## Rulings, not stalls

A **product** decision the ticket does not answer stops the run: comment the
gap, mark `blocked`. A **technical** decision is yours, recorded before acting:

```text
Ruling: <what you decided> — <why> — <what it costs if wrong>
```

These also stop you: an irreversible or destructive operation, a
security-sensitive action, a side effect outside the worktree that needs
consent, or a plan so broken every path is a guess.

## Hard rules

- Never silence a check or delete a failing test to get green.
- Isolation scope is server-side; never take a boundary id from the client.
- Replace, don't stack (`sdlc-plan`); share test scaffolding.
- Previews are synthetic-only.
- Unknown or version-sensitive API: cite the official docs URL for the pinned
  version in a Ruling. Unreachable docs ⇒ record it under `Left for review`
  and do not claim it works.

## Write

`.agent/<issue>/implement.md`:

```markdown
**Status:** pass | blocked

## Slices
- Slice 1: complete (commits `<a7>`..`<b7>`, fast gate green)

## Rulings
- Ruling: <what> — <why> — <cost if wrong>

## Deviations from plan
## Left for review
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> implement pass --artifact .agent/<issue>/implement.md
```

All slices committed, tree clean, fast tier green, every slice line and Ruling
recorded. Then run `sdlc-check` and `sdlc-test` in full before any deep stage.
