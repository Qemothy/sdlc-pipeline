---
name: sdlc-domain-modeling
description: Build and sharpen a project's domain model. Use when discussing codebase terminology, writing or editing a CONTEXT.md, or recording or editing an ADR.
---

# Domain Modeling

Actively build and sharpen the project's domain model as you design: challenge
terms, invent edge-case scenarios, and write glossary and decisions down the
moment they crystallise. (Reading `CONTEXT.md` for vocabulary is a habit any
skill can do; this skill is for changing the model.)

## File structure

Single context: `CONTEXT.md` and `docs/adr/` at the repo root. If a
`CONTEXT-MAP.md` exists, the repo has multiple contexts; the map points to each
one's `CONTEXT.md` and `docs/adr/` (layout: `CONTEXT-FORMAT.md`). Create files
lazily: root `CONTEXT.md` when the first term resolves, `docs/adr/` when the
first ADR is needed.

## During the session

- **Challenge the glossary.** A term conflicting with `CONTEXT.md` is called out
  immediately: "Your glossary defines 'cancellation' as X, but you mean Y."
- **Sharpen fuzzy language.** Propose a precise canonical term: "Do you mean
  the Customer or the User?"
- **Stress-test with scenarios.** Probe edge cases and boundaries between
  concepts with concrete examples.
- **Cross-reference code.** A contradiction between what the user states and
  what the code does surfaces as a question, not a silent assumption.
- **Update `CONTEXT.md` inline** as terms resolve (format:
  `CONTEXT-FORMAT.md`). It is a glossary only: no implementation details, not a
  spec or scratch pad.
- **ADRs sparingly** (format and criteria: `ADR-FORMAT.md`).
