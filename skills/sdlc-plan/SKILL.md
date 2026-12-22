---
name: sdlc-plan
description: Use when the ticket is ready and the work needs slicing before code: multi-file changes, unclear order, or more than one acceptance criterion.
disable-model-invocation: true
---

# Plan

Read `.agent/<issue>/intake.md`. Produce the smallest plan that satisfies every
AC without leaving the tree red between slices.

## Rules

- **Vertical slices.** Each slice is a behaviour an acceptance criterion can
  observe, not a layer. A slice does not have to equal one commit: if tightly
  coupled slices share a red→green guard and must land together to keep the fast
  gate green, mark them as a commit group in `## Slices`.
- **Test first.** Name each slice's failing test(s) before its files.
- **Order by risk.** Tenant-scoped and money/data paths first, presentation
  last.
- **Stay small.** Aim for ~100 changed lines per slice and ~300–400 per ticket
  when practical. A file heading past ~1000 lines benefits from an extraction
  slice first.
- **Replace, don't stack.** Delete or merge the replaced path in the same
  slice. An alias stays only for a named external consumer in the module
  comment. No parallel middleware, parsers, clients or copy-pasted test
  transport.
- **No new dependencies** unless the ticket or spec requires one; name it and
  why, or drop it.
- **Source over memory.** Cite official docs for the pinned version of any
  platform or library API; a stale API assumption is a plan defect.
- **Money and concurrency invariants.** State the invariant and its runnable
  guard (race test, statechart, property check).
- **Rulings, not stalls.** Resolve technical choices the ticket leaves open
  with a recorded `Ruling:` in the plan. Only a genuine product contradiction
  or hard-to-reverse decision marks the plan `blocked`.

## Pre-flight scan

Before slice 1, add `## Pre-flight` to `plan.md`: one row per pair of slices
sharing a file or interface (produces vs consumes), one row per slice (tests,
files and behaviour agree with the ACs), and any plan mandate that the review
rubric treats as a defect (assertion-less test, duplicated logic, dead/replaced
path, suppression). Rule on every conflict against the spec before
implementation; a clean scan says so.

## Derive the surface

List what later deep stages cover:

- routes/endpoints changed (authz matrix `.domain.roles`, contract tests),
- tables/rows written (`.domain.isolation`, RLS, migrations),
- user-visible surfaces (a11y, screenshots, interaction performance per
  `.rendering` and `contracts/interaction-performance.md`),
- money/credits/time/locale/files/webhooks touched (adversarial families),
- queries added (N+1, indexes, round-trip bounds; `EXPLAIN ANALYZE`
  before/after for a query fix),
- observability surface (`docs/checklists/observability.md` when shipped),
- architecture guard: forbidden module edge (`commands.architecture`),
  consumer check in `.agents/checks/*`, `docs/agents/architecture.md` update.

Also list inputs and conditions the spec is **silent** on that a reasonable user
expects to work — one line each, pinned to the slice whose test owns it.

## Complexity

**Default to `simple`.** Escalate only when the change clearly crosses into a
higher tier. Count **only product-logic source files** — ignore test files,
YAML/JSON config files, docs, and mechanical path/rename edits. Record the
level and rationale under `## Complexity` in `plan.md`:

- **`simple` (1 round):** 1–2 product-logic files in a single module/layer,
  **or** a mechanical cross-file refactor (e.g. centralizing helpers/paths) with
  no new architectural seam or high-risk behaviour.
- **`medium` (2 rounds):** 3–5 product-logic files with non-trivial logic across
  multiple modules/seams (e.g. CLI + connector + compiler, or API + UI without
  high-risk mechanics).
- **`complex` (3 rounds):** Full-stack change (DB + API + UI) or new subsystem
  (≥ 6 product-logic files with new seams), **or** genuine high-risk mechanics:
  real authz/security/tenancy boundaries, non-trivial concurrency/threading or
  distributed state, destructive schema migration, or breaking API/contract
  redesign. *(Routine query refactors, adding nullable columns, or single-file
  performance fixes do not trigger `complex`.)*

Complexity controls only the audit+review round budget (`.gates.complexityRounds`);
it never disables audits. Once stamped by `gate.sh`, it is immutable.

Write `.agent/<issue>/plan.md`:

```markdown
**Status:** pass | blocked

## Complexity
- Level: simple | medium | complex
- Rationale: <slices, layers, risk factors>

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
- Families: <input, concurrency, money, time/locale, files, limits>

## Review focus
- <input or condition the spec is silent on>: <expected behaviour> · owner: Slice <n>

## Interaction performance
- <rendering → journey → budget → guard → perf-sample artifact>
  · `contracts/interaction-performance.md`; or `None — no UI, data-path, or navigation change`

## Pre-flight
| Slices | Shared file/interface | Produces | Consumes | Finding | Ruling |
|--------|----------------------|----------|----------|---------|--------|

## Conditional checks
- UI: yes/no · Queries/bundle/interaction performance: yes/no · Uploads/webhooks: yes/no

## Open questions
None.
```

## Gate

`pass` when every AC has a test, complexity is classified, and there are no
blocking product questions.

```sh
bash .agents/pipeline/scripts/gate.sh <issue> plan pass \
  --artifact .agent/<issue>/plan.md \
  --complexity <simple|medium|complex>
```
