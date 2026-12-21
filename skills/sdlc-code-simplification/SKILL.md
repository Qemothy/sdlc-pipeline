---
name: sdlc-code-simplification
description: Use after tests pass to audit the diff for duplicated styles, helpers, or logic already present in the codebase and unnecessary complexity.
disable-model-invocation: true
---

# Code Simplification

Read-only static audit of the diff and its immediate neighbours. Skip only when
the diff is purely docs or non-code config (`skip --reason "docs/config only"`).
Do **not** run unit or integration test suites here — the implementer already
ran `sdlc-test` before dispatching audits.

## 1. Duplicated logic and helpers

- Search the surrounding module and shared utilities for functions, validators,
  formatters, query builders, API helpers, or domain logic that already do what
  the diff just re-implemented.
- Flag every re-implementation with the exact existing symbol and `file:line`.

## 2. Duplicated UI and styles

- On touched UI files, check whether new CSS rules, inline styles, or custom
  components duplicate existing design tokens, shared primitives, or layout
  classes.
- Prefer extending or composing an existing shared primitive over forking one.

## 3. Unnecessary complexity and dead code

- Unused exports, parameters, branches, or fallback paths with no caller.
- Single-use wrappers, premature abstractions, or copy-pasted blocks in the
  diff that can be collapsed into one clear helper.
- Deeply nested conditionals that simplify with early returns or direct
  expressions.

## 4. Scope discipline

- Audit only what the diff adds or changes. Never demand unrelated refactoring
  outside the ticket's scope.

## Write

`.agent/<issue>/reports/code-simplification.md`:

```markdown
**Status:** pass | skip | fail

| # | Category | Diff location | Existing equivalent / Simplification | Severity |
|---|----------|---------------|--------------------------------------|----------|
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> code-simplification pass \
  --artifact .agent/<issue>/reports/code-simplification.md
```

`pass` = zero unresolved high/medium duplication or unnecessary-complexity
findings in the diff.
