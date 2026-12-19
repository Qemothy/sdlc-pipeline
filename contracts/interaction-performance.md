# Interaction performance (single owner)

The project declares its budget in `.agents/sdlc.json` `quality.performance`
(a `doc` path plus numeric keys such as `clickToShellMs`, `lcpMs`, `inpMs`,
`clientGzipGrowthBytes`, `dataRoundTrips`). When a changed surface has no
budget, `sdlc-ux` reports the delta and marks the stage `blocked` so a human
sets one.

## Navigation model

The manifest's `rendering` (`mpa | spa | hybrid`) selects what the terms mean:

- **MPA** (server-rendered, full-document navigation): measure page-response
  time / TTFB, LCP, document weight and server round trips. Pending feedback
  means submit/disable state or optimistic UI before the next navigation; a
  "full-document reload" is the normal model, so the regression is an extra
  navigation or an added sequential request in the walk.
- **SPA** (client-routed): measure click-to-shell, in-place update latency,
  client bundle growth, awaited loader data and added sequential requests.
  Pending feedback appears before data resolves; a full-document reload is a
  regression.
- **Hybrid**: declare which surfaces are MPA and which are SPA, and judge each
  surface by its model.

## When it applies

Any change to a UI surface, a query/data path, or in-app navigation. The ticket
declares it in an `## Interaction performance` block (checked by `sdlc-intake`).

## Deterministic interaction guard

For pending feedback, in-place updates, or navigation timing, a deterministic
test asserts the structural behaviour for the project's rendering model: no
extra round trip / N+1, pending state visible before the response, and (SPA)
no full-document reload or awaited loader data, or (MPA) no extra navigation /
sequential request. It runs in CI or a required preview check — a guard that
only runs locally does not count. `sdlc-test` owns the guard; `sdlc-ux` records
the budget comparison.

## Timings and the noise rule

Wall-clock samples are evidence, not a flaky gate, unless the project defines a
deterministic budget check. A sample artifact lives at
`.agent/<issue>/evidence/perf-sample.json` and satisfies
`contracts/schemas/perf-sample.schema.json`:

- at least 5 runs alternating arms A and B;
- median, min and max for each arm;
- the named limiter (what the metric is bounded by);
- a verdict of `improved | regressed | unchanged | inconclusive`.

Validate it with `scripts/check-perf-sample.sh`; `verify-handoff.sh` rejects a
malformed artifact and requires one when a budget is declared and the UX gate
passed. A number without a tool artifact is "not measured".

## Structural regressions that fail deterministically

- extra navigation/request or sequential round trip / N+1 for MPA; extra
  full-document load, awaited loader data or missing pending feedback for SPA;
- added round trips or N+1 queries (capture `EXPLAIN ANALYZE` before/after a
  query change and revert an index that did not change the plan);
- budget breach on a declared metric (`contracts/schemas/perf-sample.schema.json`).

## Preview gates

`sdlc-smoke` owns preview measurements: Lighthouse Core Web Vitals
(`scripts/lighthouse-check.sh`, LCP ≤ 2500 ms, INP ≤ 200 ms, CLS ≤ 0.1) and the
header/redirect check (`scripts/check-headers.sh`).
