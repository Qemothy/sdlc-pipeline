---
name: sdlc-implement
description: Use when a plan exists and code is about to change: build slice by slice with a test first.
disable-model-invocation: true
---

# Implement

> Stage addendum: if `docs/agents/stages/implement.md` exists, read it before acting; it owns repo-specific rules for this stage.

Follow `.agent/<issue>/plan.md` in order, one slice at a time.

## Progress ledger

`.agent/<issue>/implement.md` is the resume point. Create it (template below)
**before slice 1** and append after each slice:

```text
Slice <n>: complete (commits <a7>..<b7>, fast gate green)
```

After a restart or compaction, read the ledger first and trust `git log` over
memory; never redo a `complete` slice.

## Start

In the worktree, create the branch (keep it if it already exists) and set
`run.json.branch`:

```sh
# Stacked: the launch prompt names Base: <branch>@<head>
git fetch origin "<base-branch>" || git fetch origin "<base-head>"
git switch -c "sdlc/<issue>-<short-slug>" "<base-head>"
# Root:
git switch -c "sdlc/<issue>-<short-slug>" "origin/<baseBranch>"
```

Never rebase a stacked branch onto the default branch while working. Then run
`bash .agents/pipeline/scripts/baseline.sh <issue>`; a red baseline is a
pre-existing failure: record `blocked` and hand it back.

## Per slice

1. **Red.** Write the failing test(s) the plan names; run only those. A bug fix
   starts with a regression test that reproduces the report — if it will not
   fail, load `sdlc-debug`.
2. **Green.** Smallest implementation that passes; no speculative abstraction,
   no drive-by refactor.
3. **Fast tier** from `sdlc-check`. Red ⇒ fix before committing.
4. **Commit.** One per slice, imperative subject, `#<issue>`, body only when the
   *why* is not obvious.

For a bug fix, prove the regression test red by reverting the fix, then green.
A user-visible slice follows the craft rules in `sdlc-ux` (states, tokens,
shared controls, ARIA).

## Rulings, not stalls

A **product** decision the ticket does not answer stops the run: comment the
gap, mark `blocked`. A **technical** decision is yours, recorded before acting:

```text
Ruling: <what you decided> — <why> — <what it costs if wrong>
```

Only these also stop you: an irreversible or destructive operation, a
security-sensitive action, a side effect outside the worktree that needs
consent, or a plan so broken every path is a guess.

## Hard rules

- Never silence a check or delete a failing test to get green.
- Isolation scope (`.domain.isolation`: tenant/org/user) is server-side; never
  take a boundary id from the client.
- Replace, don't stack (`sdlc-plan`); share test scaffolding.
- Previews are synthetic-only; no production data.
- An API the repo does not already use, or whose versioned behaviour you are
  unsure of: read the official docs for the pinned version and cite the URL in a
  Ruling. Unreachable docs ⇒ record it under `Left for review` and do not claim
  it works.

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
