# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Roles and isolation

The manifest's `domain.isolation` (`tenant | org | user | none`) and
`domain.roles` define the boundary and actors used by intake, security,
adversarial and preview scenarios. Override this file with the concrete role
capability bundles for this repository; skills read `.domain` from the
resolved configuration and this document for role semantics.

## Before exploring, read these

- **`CONTEXT.md`** at the repo root, or
- **`CONTEXT-MAP.md`** at the repo root if it exists: it points at one `CONTEXT.md` per context. Read each one relevant to the topic.
- **`docs/adr/`**: read ADRs that touch the area you're about to work in. In multi-context repos, also check `src/<context>/docs/adr/` for context-scoped decisions.

If any of these files don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `sdlc-domain-modeling` skill creates them lazily when terms or decisions actually get resolved.

## File structure

Layouts and rules for `CONTEXT.md`, `CONTEXT-MAP.md` and `docs/adr/` live in
`skills/sdlc-domain-modeling/CONTEXT-FORMAT.md` and `ADR-FORMAT.md`. Create
files lazily; absence is not a gap.

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `CONTEXT.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `sdlc-domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, surface it explicitly rather than silently overriding:

> _Contradicts ADR-0007 (event-sourced orders), but worth reopening because…_
