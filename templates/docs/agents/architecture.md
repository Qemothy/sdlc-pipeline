# Architecture map

Pinned to a commit. Update the pin when the described modules change; the
staleness count below is the number of code commits since the pin.

- **Pinned at:** `<commit sha>`
- **Code commits since pin:** 0

## Modules and allowed dependencies

| Module | Owns | May depend on | Must not depend on |
|---|---|---|---|
| `<path>` | <responsibility> | <modules> | <modules> |

## Design-guard tests

`commands.architecture` (optional, run by the full check) enforces the allowed
edges above, plus project conventions that should fail mechanically (for
example, formatting money through the shared helper instead of by hand).
