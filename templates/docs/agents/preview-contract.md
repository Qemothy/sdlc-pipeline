# Preview contract

The interface between the SDLC pipeline and the consumer's CI and environment
adapters. Previews are synthetic-only: no production data, no production
credentials, no production sinks.

## Tier

Declare `environment.tier` in `.agents/sdlc.json`:

- `ephemeral` — per-PR environment (`provision`, `url`, `seed`, `wait-healthy`,
  `logs`, `teardown`);
- `leased` — a shared environment behind `lease <pr>` / `release <pr>` so two
  runs cannot collide; the environment must be redeployed to the exact ticket
  head SHA before checks certify it;
- `local` — a stack on the agent host scoped per worktree;
- `none` — no preview (libraries/CLIs): `sdlc-preview` records `skip` with the
  profile/tier reason, never a pass.

For `leased` environments `finish-ticket.sh` releases the lease best-effort;
`abort-run.sh` releases/tears down a run's preview when it has a PR number.

## Required check names

The `preview` stage waits for the logical checks in `.agents/sdlc.json`
`.environment.checks` (default `preview/deploy`, `preview/seed`,
`preview/e2e`), mapped to provider names through `environment.checkMap`. Every
required check must reach `success`. A red, skipped, or missing check is a
failure. A check carries the `head` SHA it ran on; a green check for another
head is stale and fails. An intended docs-only change is the sole other
exception: when every required check is `skipped` and
`.environment.docsOnlyCheck` succeeds, the stage records `skip` with that
reason.

## Environment adapter

- `provision <pr> [--head <sha>]` — create or refresh the PR-scoped environment
  at that head and return `{"url":"https://..."}` or
  `{"base":"https://...","hosts":{"<host>":"https://..."},"actors":[...]}`;
- `url <pr>` — return the same shape (`base` preferred over `url`);
- `seed <pr>` — apply the versioned synthetic fixture set, including denial
  actors for the declared `domain.isolation`; exit non-zero on partial failure;
- `wait-healthy <url>` — wait until the app responds and print the health
  payload;
- `logs <pr>` — expose deploy/application logs for diagnosis;
- `teardown <pr>` — remove the environment and prove cleanup;
- `lease <pr>` / `release <pr>` — required for `tier=leased`;
- `access <pr> [--host <name>] --json` — optional helper for gated previews
  (Cloudflare Access, basic auth): headers or a local proxy URL.

The health payload must be non-sensitive and include:
`{"env":"preview","head":"<sha>","seedMarker":"...","providerModes":{...}}`.
`scripts/check-preview-health.sh <pr>` validates the fields and compares
`head` with the ticket head. Never include secrets, tokens, or personal data.

## CI adapter

- `capabilities --json` declares `triggerModel`: `on-push | on-ready | manual`.
- `checks <pr> --json` returns normalized states plus each check's `head`.
- `trigger <pr>` requests a fresh CI + preview run at the current head.
- `rerun <run-id> --failed` retries an infrastructure failure once per cause.

## Interaction performance evidence

When a change touches a UI surface, a query/data path, or in-app navigation,
the preview stage judges by the manifest's `rendering` (`mpa | spa | hybrid`, see
`contracts/interaction-performance.md`) and verifies:

- the project's deterministic interaction guard runs in CI or a required
  preview check, not only locally, and is green;
- the project's preview timing command (for example `.commands.performanceSample`)
  or documented sampler records a baseline comparison and budget result under
  `.agent/<issue>/evidence/`;
- structural regressions for the rendering model fail deterministically;
- wall-clock timings are evidence against the project's noise rule, not a
  flaky pass/fail unless the project declares a deterministic budget check.

Projects declare the budget in `.agents/sdlc.json` `quality.performance` and/or
the doc named there.

## Rules

- A preview that cannot seed is a failed preview.
- A failed build or failed seed is a product failure, not an infrastructure
  flake.
- An infrastructure flake may be retried once via the CI adapter; a repeat is
  a real failure.
- Destroy is part of the contract: a leaked preview is a failure. Each
  consumer overrides this file with its concrete hostnames, providers,
  credential names, actor/host mapping and health/seed identifier.
