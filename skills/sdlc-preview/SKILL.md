---
name: sdlc-preview
description: Use when CI has deployed the PR preview and its environment must be verified.
disable-model-invocation: true
---

# Preview

Contract: `docs/agents/preview-contract.md` (local override, else
`.agents/pipeline/templates/docs/agents/preview-contract.md`). If the CI or
preview checks are missing, the gate is **blocked** — never fall back to a
local deploy. The external operations go through the adapters:
`.agents/pipeline/bin/sdlc ci ...` and `.agents/pipeline/bin/sdlc environment ...`.

## Wait

CI and preview trigger rules follow `contracts/ci-retries.md`. If the PR is
still draft or a fix was pushed, request a fresh run at the current head with
`bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>`.

```sh
bash .agents/pipeline/scripts/wait-for-preview.sh <pr-number>
```

It waits for the checks named in `.agents/sdlc.json` `.environment.checks`
(default `preview/deploy`, `preview/seed`, `preview/e2e`), then asks the
`environment` adapter for the preview URL. A red, skipped, or missing check is
a failure; the script does not treat a missing seed as a neutral skip. The
one exception is an intended docs-only push: when every required check is
`skipped` and the `.environment.docsOnlyCheck` check succeeded, it prints
`preview: docs-only change; preview checks skipped (no preview deployed)` and
exits 0 without a URL, so record the preview stage as skipped with that reason
rather than waiting for a URL.

Attempts are bounded per cause, not as a flat count; red classification, retry
bounds and the cold-start 503 rule are owned by `contracts/ci-retries.md`.
Only a source fix that the review budget can no longer certify blocks this gate.

## Verify

1. `GET <url>/` returns 200 and serves the application shell.
2. The health endpoint named by the preview contract returns the non-sensitive
   environment summary (environment `preview`, PR identity, seed marker, and
   provider modes as configured for synthetic previews).
3. The seed summary (or health payload) lists the synthetic fixtures with the
   actors named in `intake.md` (including a second tenant/role for denial
   walks).
4. No unexpected errors in the deploy log tail (`sdlc environment logs <pr>`).
5. Interaction performance (`contracts/interaction-performance.md`): when the
   diff changes UI, a data path, or in-app navigation, the contract's guard and
   artifact are recorded in `smoke.md` / `preview.md`.

Anything that differs from the contract is a gate failure. A preview that cannot seed is a failed preview.

An `@preview` failure whose fix touches only the test is a test-only delta
(`contracts/deltas.md`); a source fix reopens review. Rebases and deltas follow
`contracts/deltas.md`.

## Write

`.agent/<issue>/reports/preview.md`:

```markdown
**Status:** pass | fail | blocked

- URL: …
- Checks: preview/deploy pass · preview/seed pass · preview/e2e pass
- Health: <raw json>
- Tenants: <list>
- Env matrix: <verified cells>
- Interaction performance: <guard result> · <artifact / budget comparison or "none — no UI/data-path/navigation change">
- Retries: <n> (<reason>)
```

Record the gate from the script:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> preview pass \
  --artifact .agent/<issue>/reports/preview.md
```

## Gate

`pass` only when the required preview checks are green, the health endpoint and
seed summary match the contract, the deploy log has no unexpected errors, the
header/redirect check passed, and a changed UI/data-path/navigation surface has
its deterministic interaction guard green and a valid perf sample.
