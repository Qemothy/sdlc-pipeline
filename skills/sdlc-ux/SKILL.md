---
name: sdlc-ux
description: Use when the diff changes a user-visible surface or the queries behind one.
disable-model-invocation: true
---

# UX

Check `.gates.ux` in `.agents/sdlc.json`: when it is `false`, write
`status: skip` with that reason and stop.

Runs only when the diff touches a user-visible surface or the queries behind
one. If it does not, write `status: skip` with the reason and stop — a silent
pass is forbidden.

## Accessibility — any UI change

- `axe-core` on every touched route, desktop and mobile viewport. Zero new
  violations at serious/critical.
- Keyboard: reach and operate the changed control with Tab/Enter/Escape. Focus
  visible, order sane, no trap.
- Contrast: changed text and controls meet WCAG 2.2 AA.
- The primary public funnel is mobile-first: check the narrow viewport first.
- Screen reader: every changed control has an accessible name, and errors,
  saved and loading states are announced through a live region.
- Focus: dialogs trap focus and return it to the trigger; a route change moves
  focus to the new page heading.
- Reflow: the changed view works at 200% zoom and at a 320 CSS px width with no
  horizontal scrolling.
- Motion: new or changed animation respects `prefers-reduced-motion`.

## Frontend craft — any UI change

- **States:** every data view has loading, empty, error and success states; a
  pending state appears immediately on interaction.
- **Tokens only:** colours, spacing and type come from design tokens. Raw hex
  values and arbitrary pixel values added to UI files fail
  `scripts/ui-values.sh`. The same kind of element uses the same value; both
  themes are checked.
- **Shared controls:** reuse the existing control; do not fork a second button
  or dialog. Follow the WAI-ARIA authoring pattern for each widget.
- **Focus and motion:** dialogs trap and restore focus; route changes move
  focus to the heading; animation respects `prefers-reduced-motion`.

## Interaction performance

Owned by `contracts/interaction-performance.md` — read it; the rules below are
that contract's checklist, not a second copy.

- Read the project budget from `.agents/sdlc.json` `quality.performance` (and the
  doc it names, or `AGENTS.md` / the specs). If a changed surface has no declared
  budget, report the delta and mark `blocked` so a human sets one.
- Bundle delta for each touched entry point against the declared byte budget.
- Query/request count: no N+1 or added round trip; respect any round-trip bound;
  the new query uses an index or the plan says why not. Capture `EXPLAIN
  ANALYZE` before/after and revert an index that did not change the plan.
- Deterministic interaction guard: assert the structural behaviour in CI or a
  required preview check, not only locally.
- Sample performance artifacts satisfy `scripts/check-perf-sample.sh`
  (`evidence/perf-sample.json`, median of ≥5 alternating runs). Preview timings
  are collected by `sdlc-smoke` / `sdlc-preview`, not here. A number without a
  tool artifact is "not measured".

## Write

`.agent/<issue>/reports/ux.md`:

```markdown
**Status:** pass | skip | fail

## Accessibility
| Route | Viewport | axe | Keyboard | Contrast |
|-------|----------|-----|----------|----------|

## Frontend craft
| Surface | States | Tokens (ui-values.sh) | Shared controls | Themes |
|---------|--------|-----------------------|-----------------|--------|

## Interaction performance
- Budget: <declared budget> · bundle/request delta: …
- Query count: before → after · EXPLAIN ANALYZE artifact: …
- Interaction guard: <test name> · result
- Perf sample: `.agent/<issue>/evidence/perf-sample.json` · verdict
```

A test-only addition made here (for example an a11y spec) is a test-only delta:
record the walk at its head, re-run only the affected tier, and do not
invalidate check/test/security/adversarial or reopen a pass review.

Record the gate from the script:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> ux skip \
  --artifact .agent/<issue>/reports/ux.md \
  --reason "the diff has no user-visible surface or query behind one"
```

## Gate

`pass` = no new serious a11y violations and no regression against the stated
interaction-performance budgets, with the deterministic guard green. `skip` is
valid only with a written reason that the diff has no UI, query, bundle, or
navigation surface.
