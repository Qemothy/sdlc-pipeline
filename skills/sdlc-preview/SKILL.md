---
name: sdlc-preview
description: Use when CI has deployed the PR preview and its environment must be verified.
disable-model-invocation: true
---

# Preview

> Stage addendum: if `docs/agents/stages/preview.md` exists, read it before acting; it owns repo-specific rules for this stage.

Contract: `docs/agents/preview-contract.md` (local override, else
`.agents/pipeline/templates/docs/agents/preview-contract.md`). Missing CI or
preview checks are **blocked** — never fall back to a local deploy.

## Wait

Read `.environment.tier` from resolved config. For `none` (library/cli
profiles) or a profile without previews, stamp `preview` `skip` with the
profile/tier reason instead of waiting. For `leased`, acquire the lease first
(`.agents/pipeline/bin/sdlc environment lease <pr>`) so concurrent runs cannot
collide; `finish-ticket.sh`/`abort-run.sh` release/teardown via the adapter.

The preview needs a PR: if none exists, open the draft as in `sdlc-pr` §Open
(without stamping `pr`). Then request a run at the current head and wait:

```sh
bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>
bash .agents/pipeline/scripts/wait-for-preview.sh <pr-number>
```

It waits for `.environment.checks` (mapped through `.environment.checkMap`),
rejects a green check whose `head` does not match the ticket head, and prints
the preview URL (`url` or `base`). A red, skipped, missing or stale check
fails. On an intended docs-only push it prints `preview: docs-only change; …`
without a URL: stamp `skip` with that reason.

## Verify

1. `GET <url>/` returns 200 and serves the application shell.
2. `bash .agents/pipeline/scripts/check-preview-health.sh <pr>` passes: the
   health payload reports `env: "preview"`, `head` equal to the ticket head,
   `seedMarker`, and non-sensitive `providerModes`.
3. The seed lists the synthetic fixtures with the actors in `intake.md`,
   including a second isolation boundary/role per `.domain.isolation` for
   denial walks (and the host mapping from `url`/`provision` `hosts` when the
   app is host-based). A preview that cannot seed has failed.
4. `sdlc environment logs <pr>` shows no unexpected errors.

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
