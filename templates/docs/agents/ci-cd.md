# CI/CD contract

The pipeline reads all project commands and gate switches from the resolved
configuration (core defaults <- selected stack packs <- `.agents/sdlc.json`);
the commands table in the manifest is canonical.

## Commands

Commands are typed capabilities: `commands.static` is an array of
`{id, run}` entries; other commands are strings or `{id, run, targets,
targetsFrom, needs}`. Required categories are `static`, `unit`, `build`; a
missing category needs `waivers.<category>` with a reason. Optional commands
include `install`, `lintChanged`, `formatCheck`, `integration`, `e2e`,
`e2eList`, `coverageChanged`, `dependencyAudit`, `deadCode`, `architecture`,
`performanceSample`, `prePush`, `mutation`.

Skills never hardcode a toolchain; they run resolved commands
(`sdlc config resolve`). `doctor` checks every `needs` entry through the
`tools` probes and fails early when a required tool/environment is absent.

## Checks and plugins

Core, stack-pack and consumer checks follow `contracts/checks.md`
(`<check> --base <sha> --head <sha>` -> findings JSON, exit 0/1/2).
Consumer checks live in `.agents/checks/*`. `sdlc check run` aggregates them;
the handoff re-runs the core floor and security checks.

## Triggers and evidence

- The ci adapter declares `triggerModel` (`on-push | on-ready | manual`);
  checks report the `head` SHA they ran on; `environment.checkMap` maps
  logical check names to provider names.
- Ladder tiers, gates, and handoff are enforced by `scripts/gate.sh`,
  `scripts/handoff.sh`, and `scripts/verify-handoff.sh`.
- `evidence.sh` records command id and category so handoff verifies that a
  test-category command passed at the final head for test-only deltas.
- A red gate is diagnosed before retrying; infrastructure retries are bounded
  to one per cause and recorded as evidence.

## Credentials

Secrets live in the provider's environment/secret store, never in the manifest
or the repository. Each adapter documents the environment variables it reads.
The pipeline requires no credentials of its own.
