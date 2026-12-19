---
name: sdlc-frontend
description: Use when a slice changes a user-visible surface; concrete frontend recipes for states, tokens, shared controls, accessibility patterns and performance.
disable-model-invocation: true
---

# Frontend craft

Concrete recipes for developing agents. Each rule is positive where possible:
do the thing, not only "avoid" the opposite.

## Every data view has four states

Render **loading**, **empty**, **error** and **success** explicitly. A spinner or
skeleton appears immediately on interaction (within the first paint); the
pending state is visible before the response arrives. Errors show what failed
and what to do next, not a raw stack.

## Tokens, not values

- Use the design tokens for colour, spacing, radius, type and shadow. No raw
  hex, `rgb()`/`hsl()` literals or arbitrary pixel values in components
  (`ui-values.sh` fails the diff).
- One kind of element gets one value: buttons of the same rank, inputs and
  headings share tokens across every touched screen.
- Check both themes and the narrow (320 CSS px, 200% zoom) viewport.

## Reuse before adding

Use the existing button, input, dialog and layout primitives. If one is missing,
extend the shared control rather than forking a second one in the feature.

## Accessible widget patterns

Follow the WAI-ARIA Authoring Practices pattern for each widget you touch
(dialog, combobox, menu, tabs, disclosure). Every control has an accessible
name; async results and errors are announced through a live region; dialogs
trap focus and return it to the trigger; a route change moves focus to the main
heading. Keyboard reach and operate come before hover polish.

## Interaction performance

Follow `contracts/interaction-performance.md`:

- shell/route commits without awaiting loader data; pending feedback immediate;
- no added sequential round trip or N+1 query; use an index or explain why not;
- keep the bundle delta inside the declared budget; a number without a tool
  artifact is "not measured";
- deterministic structural guard in CI or a required preview check, not only
  locally.

## Component and state hygiene

- Keep state at the lowest owner that needs it; derive what can be derived.
- Do not copy server data into local state unless the screen edits it.
- A component replacement deletes the old component in the same slice
  (replace, don't stack).
- Test behaviour through roles/labels (user-visible), not DOM shape.
