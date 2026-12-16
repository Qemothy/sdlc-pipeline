# CI/CD contract

The pipeline reads all project commands and gate switches from
`.agents/sdlc.json`; the commands table there is canonical.

## Commands

- `commands.typecheck`, `commands.lint`, `commands.lintChanged`,
  `commands.formatCheck`, `commands.build` — static gate.
- `commands.unit`, `commands.integration`, `commands.e2e`, `commands.e2eList` —
  test tiers.
- `commands.coverageChanged`, `commands.dependencyAudit`, `commands.install` —
  coverage and dependency gates.
- `commands.prePush` — optional local pre-push aggregate.

Skills never hardcode a toolchain (`bun`, `npm`, `pytest`, ...); they run the
manifest command. `AGENTS.md` may mirror the table for humans, but the manifest
is what scripts read.

## Triggers and evidence

The pipeline's execution model is documented in the skills:

- Ladder tiers, gates, and handoff are enforced by
  `scripts/gate.sh`, `scripts/handoff.sh`, and `scripts/verify-handoff.sh`.
- CI adapters own provider triggers (`ci trigger`) and check states
  (`ci checks`). Never rely on a plain push to start CI on providers that
  trigger on review readiness.
- A red gate is diagnosed before retrying; infrastructure retries are bounded
  to one per cause and recorded as evidence.

## Credentials

Secrets live in the provider's environment/secret store, never in the manifest
or the repository. Each adapter documents the environment variables it reads.
The pipeline requires no credentials of its own.
