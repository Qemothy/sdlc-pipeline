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

CI and the preview trigger on the provider's review-ready transition (on
GitHub `pull_request: ready_for_review`), never on a push. If the PR is still
draft, there are no checks to wait for yet: start them once with
`bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>` (calls the `ci`
adapter's `trigger`). After pushing a fix to an already-ready PR, that same
script requests a fresh run at the new head; a plain push deploys nothing.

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

Attempts are bounded per **cause**, never as a flat count:

- An **infrastructure failure** (runner, DNS, a cold-start timeout, or a
  cold-start **503** on the first page load immediately after a fresh deploy
  while the health endpoint is green, the seed check passed, and a direct GET
  seconds later returns 200) is re-run once with
  `.agents/pipeline/bin/sdlc ci rerun <run-id> --failed` (when the adapter
  declares `rerun`; otherwise in the provider UI); it does not spend the fix
  budget and needs no commit or draft↔ready toggle. Record the run id and retry
  as evidence. **Bound:** one re-run per cause — if the 503 reproduces on the
  re-run or a direct request still returns 503, it is a real preview failure;
  debug it instead of re-running again.
- A red `@preview` walk whose cause is in the **test** (a wait, timeout,
  fixture, or navigation ordering) is a test-only defect. Fix the spec, commit,
  push, and run `bash .agents/pipeline/scripts/retrigger-ci.sh <pr-number>` to start a
  fresh CI + preview run at the new head; each deliberate re-trigger is a fresh
  attempt, so keep fixing the test until it is green. A test-caused red is
  never a reason to record `blocked`.
- A failed **build** or a failed **seed** is not infrastructure — read the job
  log, quote the first actionable line, and stop.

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
   diff changes UI, a data path, or in-app navigation, the deterministic
   interaction guard is green in the required preview checks, and `smoke.md` /
   `preview.md` record the budget comparison and a valid
   `evidence/perf-sample.json` (or the explicit no-budget gap).

Anything that differs from the contract is a gate failure. A preview that cannot seed is a failed preview.

An `@preview` failure whose fix touches only the test (a wait, timeout, or
fixture) is a test-only delta: fix the spec, re-run `preview/e2e`, and record
the evidence. It does not reopen review after a pass; a source fix does.

Rebases and deltas follow `contracts/deltas.md`: a clean rebase carries its
pass round with `review-round.sh rebase <issue> <head> --reason <text>` and
opens no round.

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
