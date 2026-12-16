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
- The public booking funnel is mobile-first: check the narrow viewport first.
- Screen reader: every changed control has an accessible name, and errors,
  saved and loading states are announced through a live region.
- Focus: dialogs trap focus and return it to the trigger; a route change moves
  focus to the new page heading.
- Reflow: the changed view works at 200% zoom and at a 320 CSS px width with no
  horizontal scrolling.
- Motion: new or changed animation respects `prefers-reduced-motion`.

## Performance — only when queries or bundles change

- Bundle delta for the touched entry point (budget from `AGENTS.md` or the
  profile's quality config; if no budget exists, report the delta and mark
  `blocked`).
- Query count for the changed flows: no N+1 introduced; the new query uses an
  index or the plan says why not.
- Core Web Vitals on the preview are measured in `sdlc-smoke`, not here.

## Write

`.agent/<issue>/reports/ux.md`:

```markdown
**Status:** pass | skip | fail

## Accessibility
| Route | Viewport | axe | Keyboard | Contrast |
|-------|----------|-----|----------|----------|

## Performance
- Bundle delta: … kB
- Query count: before → after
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
budgets. `skip` is valid only with a written reason that the diff has no UI or
query surface.
