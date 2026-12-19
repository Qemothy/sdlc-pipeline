---
name: sdlc-preview
description: Use when CI has deployed the PR preview and its environment must be verified.
disable-model-invocation: true
---

# Preview

Contract: `docs/agents/preview-contract.md` (local override, else
`.agents/pipeline/templates/docs/agents/preview-contract.md`). Missing CI or
preview checks are **blocked** — never fall back to a local deploy.

## Wait

The preview needs a PR: if none exists, open the draft as in `sdlc-pr` §Open
(without stamping `pr`). Then request a run at the current head and wait:

```sh
bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>
bash .agents/pipeline/scripts/wait-for-preview.sh <pr-number>
```

It waits for `.environment.checks` and prints the preview URL; a red, skipped or
missing check fails. On an intended docs-only push it prints `preview:
docs-only change; …` without a URL: stamp `skip` with that reason.

## Verify

1. `GET <url>/` returns 200 and serves the application shell.
2. The contract's health endpoint returns the non-sensitive summary
   (environment `preview`, PR identity, seed marker, provider modes).
3. The seed lists the synthetic fixtures with the actors in `intake.md`,
   including a second tenant/role for denial walks. A preview that cannot seed
   has failed.
4. `sdlc environment logs <pr>` shows no unexpected errors.

Anything that differs from the contract fails the gate.

## Write

`.agent/<issue>/reports/preview.md`:

```markdown
**Status:** pass | fail | blocked

- URL: …
- Checks: <name> <state> · …
- Health: <raw json>
- Tenants: <list>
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
