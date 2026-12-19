# sdlc-pipeline

Infrastructure- and stack-agnostic agent SDLC pipeline for OpenCode. It takes a
ticket from description to a verified, ready-to-merge change on a git server.

The pipeline owns the **process**: skills, role agents, gate scripts, templates,
and adapter contracts. A consumer repository owns the **configuration and
technology**: its manifest, adapters, product docs, specs, and code.

## Layout

```text
pipeline repo (pinned as .agents/pipeline submodule in a consumer)
├── bin/sdlc             dispatcher: doctor, config, render-agents, adapters
├── contracts/           adapter contract, manifest docs, JSON schemas
├── skills/              portable skills (sdlc-* + grilling skills)
├── agents/              role agent templates (model placeholders)
├── scripts/             deterministic gate, evidence, handoff, review scripts
├── templates/           default docs/agents/*, PR template, adapter skeletons
├── contracts/           adapter/manifest contracts, delta and perf contracts, schemas
├── docs/                rule-enforcer table, skill authoring, checklists
├── evals/               behaviour eval cases + fixtures for stage skills
├── tests/               fixture tests for the enforcement scripts
├── conformance/         fixture adapters + dispatcher conformance harness
└── .github/workflows/   pipeline self-check (shellcheck, linters, tests)
```

The pipeline tests itself: `bin/check.sh` runs shellcheck, the skill linter,
doc drift, the rule→enforcer table, eval static validation, the script fixture
tests, and adapter conformance — the same set CI runs.

Self-improvement: after a run, `scripts/reflect.sh <issue>` gathers facts into
`lessons.md`; a mistake seen twice becomes a check (architecture → types →
lint → test → docs last); `scripts/gotchas.sh` records the rest;
`scripts/housekeeping.sh` is a read-only weekly report; `scripts/eval-run.sh`
measures skill changes against a pinned model. See `docs/skill-authoring.md`.

Consumer repository:

```text
.agents/
├── pipeline/            this repository (git submodule, pinned tag)
├── sdlc.json            project manifest (profile, commands, gates, models)
└── adapters/            concrete consumer-owned executables
    ├── tickets
    ├── codehost
    ├── ci
    └── environment
.opencode/agents/        rendered from pipeline templates via `sdlc render-agents`
docs/agents/*            optional local overrides of pipeline doc templates
```

OpenCode discovers the pipeline skills through the project `opencode.json`:

```json
{ "skills": [".agents/pipeline/skills"] }
```

## Consumer quickstart

1. Add this repository as a submodule at `.agents/pipeline`.
2. Copy `templates/sdlc.example.json` to `.agents/sdlc.json` and fill in
   commands, gates, models, and environment check names.
3. Implement the four adapters under `.agents/adapters/<capability>` by
   following `contracts/adapters.md`. Any language works; each must be
   executable and declare its capabilities.
4. Render the role agents and verify the wiring:

   ```sh
   .agents/pipeline/bin/sdlc render-agents
   .agents/pipeline/bin/sdlc doctor
   ```

5. Coordinate with a batch: `opencode run --agent orchestrator "develop 12 14"`.

## Capabilities

The dispatcher exposes four consumer-implemented capabilities:
`tickets`, `codehost`, `ci`, and `environment`. See `contracts/adapters.md` for
verbs, JSON shapes, exit codes, optional fallbacks, and the preview environment
contract (provision, url, seed, wait-healthy, logs, teardown).

## Development

Run the fixture conformance harness from this repository:

```sh
bash conformance/run.sh
bash bin/check.sh
```

It creates a temporary consumer with fixture adapters, renders agents, validates
the manifest, tests dispatcher resolution and plan guards, and proves a missing
adapter fails closed.
