---
name: sdlc-ux
description: Use when the diff changes a user-visible surface or the queries behind one.
disable-model-invocation: true
---

# UX

> Stage addendum: if `docs/agents/stages/ux.md` exists, read it before acting; it owns repo-specific rules for this stage.

Runs only when the diff touches a user-visible surface or the queries behind
one; otherwise stamp `skip` with that reason. `sdlc-implement` builds to the
craft rules below; this stage verifies them.

## Accessibility

- `axe-core` on every touched route, narrow viewport first, then desktop: zero
  new serious/critical violations.
- Keyboard: reach and operate the changed control with Tab/Enter/Escape; focus
  visible, order sane, no trap. Dialogs trap focus and return it to the
  trigger; a route change moves focus to the page heading.
- Contrast meets WCAG 2.2 AA. Every changed control has an accessible name;
  errors, saved and loading states are announced through a live region.
- Reflow at 200 % zoom and 320 CSS px with no horizontal scroll. Animation
  respects `prefers-reduced-motion`.

## Frontend craft

- **States:** every data view has loading, empty, error and success; pending
  feedback appears on interaction before the response. Errors say what failed
  and what to do next.
- **Tokens only:** colours, spacing and type from design tokens
  (`scripts/ui-values.sh`); same element, same value; both themes checked.
- **Shared controls:** extend the existing primitives rather than forking one;
  follow the WAI-ARIA pattern for each widget.
- **State hygiene:** state at the lowest owner; derive what can be derived; no
  server data copied into local state unless the screen edits it. Test through
  roles and labels, not DOM shape.

## Interaction performance

Follow `contracts/interaction-performance.md` using `.rendering` (`mpa | spa |
hybrid`): MPA measures page response/TTFB/LCP, document weight, round trips and
pending submit state; SPA measures click-to-shell, in-place update, bundle
growth, awaited loader data and added sequential requests. A changed surface
with no declared budget: report the delta and mark `blocked`.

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
