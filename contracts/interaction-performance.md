# Interaction performance (single owner)

The project declares its budget in `.agents/sdlc.json` `quality.performance`
(a `doc` path plus numeric keys such as `clickToShellMs`, `lcpMs`, `inpMs`,
`clientGzipGrowthBytes`, `dataRoundTrips`). When a changed surface has no
budget, `sdlc-ux` reports the delta and marks the stage `blocked` so a human
sets one.

## When it applies

Any change to a UI surface, a query/data path, or in-app navigation. Intake
requires the ticket's `## Interaction performance` block (journeys, budget,
deterministic guard, or an explicit "None — no UI, data-path, or navigation
change"). A ticket without it is `blocked` at intake.

## Deterministic interaction guard

For pending feedback, in-place updates, or shell-first navigation, a
deterministic test asserts the structural behaviour (no full-document reload,
no awaited loader data request, pending state visible before the response,
no added sequential round trip / N+1). It runs in CI or a required preview
check — a guard that only runs locally does not count. `sdlc-test` owns the
guard; `sdlc-ux` records the budget comparison.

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

- extra full-document load; awaited loader data; missing pending feedback;
- added round trips or N+1 queries (capture `EXPLAIN ANALYZE` before/after a
  query change and revert an index that did not change the plan);
- budget breach on a declared metric (`contracts/schemas/perf-sample.schema.json`).

## Preview gates

`sdlc-smoke` / `sdlc-preview` own preview measurements: Lighthouse thresholds
LCP ≤ 2500 ms, INP ≤ 200 ms, CLS ≤ 0.1 (`scripts/lighthouse-check.sh`; category
scores are warnings because local runs are noisy), and the preview header/redirect
check (`scripts/check-headers.sh`).
