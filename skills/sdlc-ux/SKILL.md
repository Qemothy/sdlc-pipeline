---
name: sdlc-ux
description: Use when the diff changes a user-visible surface or the queries behind one.
disable-model-invocation: true
---

# UX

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

## Frontend craft — build and verify

- **States:** every data view has loading, empty, error and success states; a
  pending state appears immediately on interaction (within the first paint),
  before the response arrives. Errors show what failed and what to do next, not
  a raw stack.
- **Tokens only:** colours, spacing and type come from design tokens. Raw hex,
  `rgb()`/`hsl()` literals and arbitrary pixel values added to UI files fail
  `scripts/ui-values.sh`. The same kind of element uses the same value; both
  themes are checked.
- **Shared controls:** reuse the existing button, input, dialog and layout
  primitives; extend the shared control rather than forking a second one.
  Follow the WAI-ARIA authoring pattern for each widget; keyboard reach and
  operate come before hover polish.
- **Focus and motion:** dialogs trap and restore focus; route changes move
  focus to the heading; animation respects `prefers-reduced-motion`.
- **State hygiene:** keep state at the lowest owner that needs it; derive what
  can be derived. Do not copy server data into local state unless the screen
  edits it. A component replacement deletes the old component in the same slice
  (replace, don't stack). Test behaviour through roles/labels (user-visible),
  not DOM shape.

## Interaction performance

Owned by `contracts/interaction-performance.md` — read it; it is the single
owner of the budget, bundle/query metrics, deterministic interaction guard and
perf-sample artifact. If a changed surface has no declared budget, report the
delta and mark `blocked` so a human sets one.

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

A test-only addition made here (for example an a11y spec) follows
`contracts/deltas.md`.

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
