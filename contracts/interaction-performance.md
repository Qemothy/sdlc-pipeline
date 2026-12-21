# Interaction performance (single owner)

The project declares its budget in `.agents/sdlc.json` `quality.performance`
(a `doc` path plus numeric keys such as `clickToShellMs`, `lcpMs`, `inpMs`,
`clientGzipGrowthBytes`, `dataRoundTrips`). When no budget is declared,
`sdlc-ux` notes any measured delta and continues instead of blocking; when a
budget is declared, it compares against it.

## Navigation model

The manifest's `rendering` (`mpa | spa | hybrid`) selects what the terms mean:

- **MPA** (server-rendered): measure page-response/TTFB, LCP, document weight,
  server round trips, and pending submit/disable state before navigation. A
  regression is an extra navigation or sequential request in the walk.
- **SPA** (client-routed): measure click-to-shell, in-place update latency,
  bundle growth, awaited loader data and added sequential requests. Pending
  feedback appears before data resolves; a full-document reload is a regression.
- **Hybrid**: declare which surfaces are MPA/SPA; judge each by its model.

## When it applies

Any change to a UI surface, a query/data path, or in-app navigation. Record it
in the ticket's `## Interaction performance` block when present; `sdlc-intake`
records `None` when the section does not apply.

## Deterministic interaction guard

For pending feedback, in-place updates or navigation timing, a deterministic
test asserts the structural behaviour of the rendering model: no extra round
trip/N+1, pending state visible before the response, SPA no full-document reload
or awaited loader data, MPA no extra navigation/sequential request. It must run
in CI or a required preview check — local-only does not count. `sdlc-test` owns
the guard; `sdlc-ux` records the budget comparison.

## Timings and the noise rule

Wall-clock samples are evidence, not a flaky gate, unless the project defines a
deterministic budget check. Sample artifact:
`.agent/<issue>/evidence/perf-sample.json` per
`contracts/schemas/perf-sample.schema.json` — ≥5 runs alternating arms A/B,
median/min/max per arm, the named limiter, and a verdict (`improved | regressed |
unchanged | inconclusive`). Validate with `scripts/check-perf-sample.sh`;
`verify-handoff.sh` requires a valid one when a budget is declared and the UX
gate passed. A number without a tool artifact is "not measured".

## Structural regressions that fail deterministically

- extra navigation/request or sequential round trip / N+1 for MPA; extra
  full-document load, awaited loader data or missing pending feedback for SPA;
- added round trips or N+1 queries (capture `EXPLAIN ANALYZE` before/after a
  query change and revert an index that did not change the plan);
- budget breach on a declared metric (`contracts/schemas/perf-sample.schema.json`).

## Preview gates

`sdlc-smoke` owns preview measurements: Core Web Vitals via
`scripts/lighthouse-check.sh` and the header/redirect check via
`scripts/check-headers.sh` (thresholds live in the script).
