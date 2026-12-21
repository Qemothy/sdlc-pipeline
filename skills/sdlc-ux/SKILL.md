---
name: sdlc-ux
description: Use when the diff changes a user-visible surface or the queries behind one.
disable-model-invocation: true
---

# UX

Runs only when the diff touches a user-visible surface or the queries behind
one; otherwise stamp `skip` with that reason. `sdlc-implement` builds to the
craft rules below; this stage verifies them. Do **not** run the unit/integration
test suite here — the implementer already ran `sdlc-test` before dispatching
audits.

## Accessibility

- `axe-core` on every touched route, narrow viewport first, then desktop: zero
  new serious/critical violations.
- Keyboard walk of every changed control: focus visible, order sane, dialogs
  trap and restore focus, route change moves focus to the heading.
- WCAG 2.2 AA contrast; accessible names; errors, saved and loading states
  announced through a live region.
- Reflow at 200 % zoom and 320 px with no horizontal scroll; reduced motion is
  respected.

## Frontend craft

- **States:** every data view has loading, empty, error and success; pending
  feedback appears on interaction before the response; errors say what failed
  and what to do next.
- **Tokens only:** colours, spacing and type from design tokens
  (`scripts/ui-values.sh`); same element, same value; both themes checked.
- **Shared controls:** extend existing primitives, never fork one; follow the
  WAI-ARIA pattern per widget.
- **State hygiene:** state at the lowest owner; derive what can be derived; test
  through roles and labels, not DOM shape.

## Interaction performance

Follow `contracts/interaction-performance.md` using `.rendering` when
`quality.performance` is declared; if no budget is declared, note the delta if
measured and continue.

## Write

`.agent/<issue>/reports/ux.md`:

```markdown
**Status:** pass | skip | fail

## Accessibility
| Route | Viewport | axe | Keyboard | Contrast |
|-------|----------|-----|----------|----------|

## Frontend craft
| Surface | States | Tokens | Shared controls | Themes |
|---------|--------|--------|-----------------|--------|

## Interaction performance
- Budget · bundle/request delta · query count before → after (EXPLAIN artifact)
- Guard: <test> · result · Perf sample: `evidence/perf-sample.json` · verdict
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> ux pass \
  --artifact .agent/<issue>/reports/ux.md
```

`pass` = no new serious a11y violation and no regression against the budget,
with the guard green.
