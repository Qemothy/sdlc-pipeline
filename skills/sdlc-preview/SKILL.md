---
name: sdlc-preview
description: Use when CI has deployed the PR preview and its environment must be verified.
disable-model-invocation: true
---

# Preview

Contract: `docs/agents/preview-contract.md` (local override, else the pipeline
template). Missing CI or preview checks are **blocked** — never fall back to a
local deploy.

## Wait

Read `.environment.preview.mode` and `.environment.preview.availableAt`. Stamp
`preview` `skip` with a reason when `.environment.preview.mode == "none"`
(library/cli profiles) or when the diff touches no user-visible UI or HTTP
routes (e.g. backend/CLI/compiler/docs-only change).
For `pool`, acquire a lease first
(`.agents/pipeline/bin/sdlc environment lease <pr>`); for `dev`, run
`.agents/pipeline/bin/sdlc environment provision --role preview <pr>` to reset
and start the worktree stack. `finish-ticket.sh` and `abort-run.sh`
release/teardown via the adapter against the ticket's worktree.

When `.environment.preview.availableAt == "worktree"`, the isolated worktree
preview is available without waiting for PR CI checks:

```sh
.agents/pipeline/bin/sdlc environment provision --role preview [<pr>] --json
.agents/pipeline/bin/sdlc environment url --role preview --json
```

Use the returned URL/base and skip `wait-for-preview.sh`; verify with
`check-preview-health.sh --url <url>` and `sdlc environment logs --role preview`.

When `.environment.preview.availableAt == "draft-pr"` (the default), the
preview needs a PR: if none exists, open the draft as in `sdlc-pr` §Open
(without stamping `pr`). Then:

```sh
bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>
bash .agents/pipeline/scripts/wait-for-preview.sh <pr-number>
```

`wait-for-preview.sh` rejects a red, skipped, missing or stale check and prints
the preview URL. On an intended docs-only push it prints `preview: docs-only
change; …` without a URL: stamp `skip` with that reason.

## Verify

1. `GET <url>/` returns 200 and serves the application shell.
2. `bash .agents/pipeline/scripts/check-preview-health.sh <pr>` passes (or
   `--url <url>` for a worktree-available preview).
3. When `.domain.isolation != "none"` or `.domain.roles` is non-empty, verify
   the seed lists synthetic fixtures with the actors in `intake.md`, including
   a second isolation boundary/role for denial walks (and the host mapping when
   host-based). Otherwise skip seed-actor checks.
4. `sdlc environment logs <pr>` (or `--role preview` for a worktree preview)
   shows no unexpected errors.

Anything that differs from the contract fails the gate.

## Write

`.agent/<issue>/reports/preview.md`:

```markdown
**Status:** pass | fail | blocked

- URL: … (base/url · hosts: …)
- Checks: <logical name -> provider name> <state> @<head> · …
- Health: <raw json>
- Actors / isolation boundaries: <list>
- Env matrix: <verified cells>
- Retries: <n> (<reason>)
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> preview pass \
  --artifact .agent/<issue>/reports/preview.md
```

`pass` only when the required checks are green and health, seed and logs match
the contract.
