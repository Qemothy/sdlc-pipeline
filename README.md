# sdlc-pipeline

Infrastructure- and stack-agnostic agent SDLC pipeline for OpenCode. It takes a
ticket from description to a verified, ready-to-merge change on a git server.

The pipeline owns the **process**: skills, role agents, gate scripts, stack
packs, templates, and adapter/check contracts. A consumer repository owns the
**configuration and technology**: its manifest, adapters, checks, product docs,
specs, and code.

## Layout

```text
pipeline repo (pinned as .agents/pipeline submodule in a consumer)
├── bin/sdlc             dispatcher: doctor, config resolve/explain, init,
│                        render-agents, check run, adapters
├── config/              core-defaults.json (language-neutral defaults)
├── packs/               stack packs: data + dependency extractors
├── checks/              core check plugins (findings JSON contract)
├── skills/              portable skills (sdlc-* + prefixed sdlc-grilling /
│                        sdlc-domain-modeling helpers)
├── agents/              role agent templates (model/reviewer/skill placeholders)
├── scripts/             deterministic gate, evidence, handoff, review scripts
├── templates/           default docs/agents/*, PR template, adapter skeletons
├── contracts/           manifest, adapter, check, delta, perf contracts + schemas
├── docs/                rule-enforcer table, stack packs, skill authoring
├── evals/               behaviour eval cases + fixtures for stage skills
├── tests/               fixture tests for enforcement, packs and checks
├── conformance/         fixture adapters, stack fixtures, conformance harness
└── .github/workflows/   pipeline self-check
```

Resolution order for all configuration is **core defaults <- selected stack
packs <- `.agents/sdlc.json`**. `sdlc config resolve` prints the merged JSON;
`config explain <path>` shows value and sources. Core scripts and checks read
path classes, suppression/assertion patterns, migration detectors and
dependency extractors from that resolved config — they never hardcode a
language extension or toolchain (`scripts/check-portability.sh` enforces it).

The pipeline tests itself: `bin/check.sh` runs shellcheck, shell syntax, Python
check compile, the skill linter, doc drift, the rule→enforcer table, eval static
validation, script/pack/check fixture tests, stack-fixture scans (Django + TS
SPA) and adapter conformance — the same set CI runs.

Self-improvement: after a run, `scripts/reflect.sh <issue>` gathers facts into
`lessons.md`; a mistake seen twice becomes a check (architecture → types →
lint → test → docs last); `scripts/gotchas.sh` records the rest;
`scripts/housekeeping.sh` is a read-only weekly report; `scripts/eval-run.sh`
measures skill changes against a pinned model. See `docs/skill-authoring.md`.

Consumer repository:

```text
.agents/
├── pipeline/            this repository (git submodule, pinned commit)
├── sdlc.json            project manifest (profile, stack packs, commands, gates)
├── adapters/            concrete consumer-owned executables
│   ├── tickets  codehost  ci  environment
└── checks/              optional consumer check plugins (findings JSON)
.opencode/agents/        rendered from pipeline templates via `sdlc render-agents`
docs/agents/*            optional local overrides of pipeline doc templates
docs/agents/stages/*.md  optional per-stage addenda read by each sdlc-* skill
```

OpenCode discovers the pipeline skills through the project `opencode.json`:

```json
{ "skills": [".agents/pipeline/skills"] }
```

Avoid name collisions with repository skills: generic pipeline helpers are
prefixed (`sdlc-grilling`, `sdlc-domain-modeling`). Add repository skills the
implementer agent may load via `agents.extraSkills` in the manifest.

## Consumer quickstart

1. Add this repository as a submodule at `.agents/pipeline`.
2. Scaffold `.agents/sdlc.json` with `sdlc init --packs <a,b> --profile <web-app|api-service|library|cli>`
   (or copy `templates/sdlc.example.json`) and fill in real models, commands
   and gates. See `contracts/manifest.md` and `docs/stack-packs.md`.
3. Implement the four adapters under `.agents/adapters/<capability>` by
   following `contracts/adapters.md` (any language). Declare the environment
   tier (`ephemeral | leased | local | none`) and the CI `triggerModel`.
4. Add optional consumer checks in `.agents/checks/*` following
   `contracts/checks.md`.
5. Render the role agents and verify the wiring:

   ```sh
   .agents/pipeline/bin/sdlc render-agents
   .agents/pipeline/bin/sdlc doctor
   ```

6. Coordinate with a batch: `opencode run --agent orchestrator "develop 12 14"`.

## Capabilities

The dispatcher exposes four consumer-implemented capabilities: `tickets`,
`codehost`, `ci`, `environment` (`contracts/adapters.md`).

Key mechanics live in their contracts, not here:

- **Manifest, typed commands, gates, profiles, governance** — `contracts/manifest.md`
- **Stack packs, profiles and tiers, domain/rendering** — `docs/stack-packs.md`
- **Checks and consumer check plugins** — `contracts/checks.md`

## Development

Enable the pre-push hook once per clone (runs `bin/check.sh` before every push):

```sh
git config core.hooksPath .githooks
```

Run the checks manually:

```sh
bash conformance/run.sh
bash bin/check.sh
```

`bin/check.sh` requires `shellcheck` (set `SDLC_SKIP_SHELLCHECK=1` to skip it
deliberately); `git push --no-verify` bypasses the hook for one push.

It creates a temporary consumer with fixture adapters, renders agents, validates
the manifest, tests dispatcher resolution and plan guards, and proves a missing
adapter fails closed. Stack tests copy `conformance/fixtures/stacks/{django,spa-ts}`
and prove the same checks work across stacks.
