---
name: sdlc-plan
description: Use when the ticket is ready and the work needs slicing before code: multi-file changes, unclear order, or more than one acceptance criterion.
disable-model-invocation: true
---

# Plan

> Stage addendum: if `docs/agents/stages/plan.md` exists, read it before acting; it owns repo-specific rules for this stage.

Read `.agent/<issue>/intake.md`. Produce the smallest plan that satisfies every
AC without leaving the tree red between slices.

## Rules

- **Vertical slices.** Each slice is a behaviour the acceptance criteria can
  observe, not a layer ("add the table" is not a slice).
- **Test first.** Name the failing test(s) for each slice before naming files.
  These become `sdlc-test`'s traceability map.
- **Order by risk.** Tenant-scoped and money/data paths first; presentation last.
- **Stay small.** Aim for about 100 changed lines per slice, and accept about 300
  for one logical change. If the ticket estimate exceeds ~400 changed lines,
  split the ticket and say so. A slice that would take a file past about 1000
  lines plans an extraction slice first.
- **Replace, don't stack.** When a slice replaces a path, delete or merge the
  old path in the same slice. Keep an additive alias only when a documented
  external consumer still calls it, and name that consumer in the module
  comment. Do not leave parallel middleware, response parsers, clients, or
  copy-pasted test transport for a later cleanup.
- **No new dependencies** unless the ticket or a spec section requires one.
  Name the dependency and why, or drop it.
- **Source over memory.** For any platform or library API the project uses,
  check the official documentation for the pinned version and cite the URL in
  the plan. A stale API assumption is a plan defect, not an implementation
  detail.
- **Money and concurrency invariants.** When a slice touches money, credits,
  quotas or concurrency, state the invariant in the plan and name its guard: a
  deterministic race test, a statechart, or a formal check (property/invariant
  test) — whichever the project can run; a `TLA+`-style spec is a bonus, the
  runnable guard is the requirement.
- **Domain language.** Use `sdlc-domain-modeling` when a term is fuzzy or a decision
  is hard to reverse (glossary term in `CONTEXT.md`, ADR sparingly). A product
  decision the ticket leaves open is not a ruling: stop and mark the plan
  blocked.

## Pre-flight scan

Before slice 1, scan the plan against itself and write the result under
`## Pre-flight` in `plan.md`:

- One row for every pair of slices that share a file or interface: what one
  produces against what the other consumes, and what you found.
- One row for every slice: whether its tests, files and behaviour agree with
  each other and with the ACs.
- Anything the plan mandates that the review rubric treats as a defect (a test
  that asserts nothing, duplicated logic, dead/replaced paths left in place, a
  suppression).

The scan is a table, not a verdict. Rule on every conflict against the spec
before implementation; a clean scan says so explicitly.

## Derive the surface

From the diff the ticket implies, list what the later deep stages must cover:

- routes/endpoints added or changed (authz matrix from `.domain.roles`,
  contract tests),
- tables/rows written (isolation boundary from `.domain.isolation`, RLS,
  migrations),
- user-visible surfaces (a11y, screenshots, interaction performance by
  `.rendering`: MPA navigation/response timing or SPA pending feedback/in-place
  updates),
- money/credits/time/locale/files/webhooks touched (adversarial families),
- queries added (N+1, indexes, round-trip/statement bounds; `EXPLAIN ANALYZE`
  before/after required for a query fix),
- observability surface (logs, metrics, traces, alerts, health — use
  `docs/checklists/observability.md` when the project ships it),
- architecture guard: does the slice add a dependency across a forbidden module
  edge (`commands.architecture`), a consumer check in `.agents/checks/*`, or
  need `docs/agents/architecture.md` updated?

Also list the inputs and conditions the spec is **silent** on that a reasonable
user would still expect to work — one line each, pinned to the slice whose test
will own it. The spec's silence is not permission for those inputs to break.

Anything you cannot place is an open question: stop and mark the plan blocked.

Write `.agent/<issue>/plan.md`:

```markdown
**Status:** pass | blocked

## Slices
1. <behaviour>
   - Seam: <module/interface>
   - Tests: <names>
   - Files: <paths>
   - Risk: <what could break>

## AC → test map
| AC | Test |
|----|------|

## Attack surface
- Authz: <routes × roles (`.domain.roles`)>
- Isolation: <rows/queries × boundary (`.domain.isolation`)>
- Families: <of: input, concurrency, money, time/locale, files, limits>

## Review focus
- <input or condition the spec is silent on>: <expected behaviour> · owner: Slice <n>

## Interaction performance
- <rendering (mpa/spa/hybrid) → journey → budget → deterministic guard →
  perf-sample artifact> · see `contracts/interaction-performance.md`; or
  `None — no UI, data-path, or navigation change`

## Pre-flight
| Slices | Shared file/interface | Produces | Consumes | Finding | Ruling |
|--------|----------------------|----------|----------|---------|--------|

## Conditional checks
- UI: yes/no · Queries/bundle/interaction performance: yes/no · Uploads/webhooks: yes/no

## Open questions
None.
```

## Gate

`pass` only when every AC has at least one test, every slice ends green, and
there are no open questions. Max 6 slices; more means the ticket is too big.
Stamp it:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> plan pass --artifact .agent/<issue>/plan.md
```
