# Preview contract

The interface between the SDLC pipeline and the consumer's CI and environment
adapters. Previews are synthetic-only: no production data, no production
credentials, no production sinks.

## Required check names

The `preview` stage waits for the checks named in `.agents/sdlc.json`
`.environment.checks` (default `preview/deploy`, `preview/seed`,
`preview/e2e`). Every required check must reach `success`. A red, skipped, or
missing check is a failure. An intended docs-only change is the sole exception:
when every required check is `skipped` and `.environment.docsOnlyCheck`
succeeds, the stage records `skip` with that reason.

## Environment adapter

The `environment` adapter owns preview lifecycle:

- `provision <pr>` — create or refresh the PR-scoped environment and return
  `{"url":"https://..."}`;
- `url <pr>` — return the current preview URL;
- `seed <pr>` — apply the versioned synthetic fixture set; exit non-zero on
  partial failure;
- `wait-healthy <url>` — wait until the app responds and print the health
  payload;
- `logs <pr>` — expose deploy/application logs for diagnosis;
- `teardown <pr>` — remove the environment and prove cleanup.

The health payload must be non-sensitive: environment name, change/PR identity,
seed marker, and provider modes (test/sink/mock). Never include secrets, tokens,
or personal data.

## CI adapter

- `checks <pr> --json` returns normalized states for every check.
- `trigger <pr>` requests a fresh CI + preview run at the current head; on
  providers triggered by review readiness this may toggle draft/ready.
- `rerun <run-id> --failed` retries an infrastructure failure once per cause.

## Interaction performance evidence

When a change touches a UI surface, a query/data path, or in-app navigation, the
preview stage verifies:

- the project's deterministic browser guard (when defined) runs in CI or a
  required preview check, not only locally, and is green;
- the project's preview timing command (for example `.commands.performanceSample`)
  or documented sampler records a baseline comparison and budget result under
  `.agent/<issue>/evidence/`;
- structural regressions (document reload, awaited loader data, missing pending
  feedback, added sequential round trips or N+1) fail deterministically;
- wall-clock timings are evidence against the project's noise rule, not a flaky
  pass/fail unless the project declares a deterministic budget check.

Projects declare the budget in `.agents/sdlc.json` `quality.performance` and/or
the doc named there.

## Rules

- A preview that cannot seed is a failed preview.
- A failed build or failed seed is a product failure, not an infrastructure
  flake.
- An infrastructure flake (runner, DNS, cold start that clears on direct retry)
  may be retried once via the CI adapter; a repeat is a real failure.
- Destroy is part of the contract: a leaked preview is a failure. Each
  consumer documents its concrete hostnames, providers, and credential names in
  this file (override).
