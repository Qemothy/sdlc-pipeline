# Project manifest

Every consumer repository has `.agents/sdlc.json` at its root. It is the only
machine-readable project configuration; prose repo rules and domain knowledge
stay in `AGENTS.md`, specs, `CONTEXT.md`, and ADRs.

The effective configuration is resolved in this order:

```text
config/core-defaults.json  <-  selected stack packs  <-  .agents/sdlc.json
```

`sdlc config resolve` prints the merged JSON and `sdlc config explain <path>`
shows its value and contributing sources (core, packs, manifest). Pack arrays
(paths, suppressions, assertions, migration patterns) concatenate; the manifest
overrides scalars and replaces arrays it declares. Stack knowledge belongs in
`packs/<name>/pack.json`; core scripts and checks carry none.

Full example: `templates/sdlc.example.json` (`sdlc init --packs ...` scaffolds
one). Fields below are the reference; `sdlc doctor` rejects unknown keys.

## Fields

- `version` — manifest schema version; currently `1`.
- `profile` — pipeline product mold: `web-app` (all gates), `api-service`
  (no UX/smoke-browser by default), `library` / `cli` (no preview; UX, smoke,
  e2e disabled; `environment.dev.mode` and `environment.preview.mode` default
  to `none`).
  A disabled stage is recorded `skip` with a reason, never a silent pass.
- `baseBranch` — default branch used for diffs and stack bases. Default `main`.
- `rendering` — `mpa | spa | hybrid`; drives the interaction-performance
  wording (page navigations vs in-place updates) and the UI craft checks.
- `stack.packs` — selected stack packs from `packs/<name>`; unknown packs fail
  `sdlc config resolve` and `sdlc doctor`. Packs supply path classes, suppression
  and assertion patterns, migration detectors, dependency extractors and
  suggested commands (`sdlc init --packs ...` scaffolds them).
- `domain.isolation` — `tenant | org | user | none`: which boundary supplies the
  denial criterion, authz matrix columns and preview actors.
  `domain.roles` optionally names the roles used in authz matrices.
- `docs` — effective docs locations; `docs/agents/<file>` resolves to the
  consumer file when present, else the pipeline template. `docs.prTemplate`
  optionally names the PR body template.
- `commands` — named shell commands. Required categories are **static** (at
  least one command, either `commands.static` entries or legacy `typecheck` /
  `lint` / `formatCheck`), **unit** and **build**; a missing required category
  needs `waivers.<category>` with a reason (a manifest edit, held for a human
  by the floor scan). `static` is an array of `{id, run}`. A command entry may
  be a string or `{id, run, targets, targetsFrom, needs, needsEnv}`: `targets`
  names the placeholder replaced by touched targets in the fast tier,
  `targetsFrom` names the resolver strategy, `needs` lists tool probes in
  `tools`, and `needsEnv` (`none | dev | preview`, defaulting to `dev` for
  integration and `preview` for e2e) declares which isolated environment the
  command needs.
  Optional commands: `install`, `lintChanged`, `formatCheck`, `integration`,
  `e2e`, `e2eList`, `coverageChanged`, `dependencyAudit`, `deadCode`,
  `architecture`, `performanceSample`, `prePush`, `mutation`.
  Skills never hardcode a toolchain; they read resolved commands.
- `tools` — probe commands keyed by tool name; `doctor` runs every probe named
  by a command `needs` and fails clearly when the tool is missing.
- `gates` — core mandatory stages are enforced (intake, plan, implement, check,
  test, review, PR/handoff); `preview` and `smoke` are optional and may record a
  reasoned `skip` (for example docs-only, backend-only, no UI, or a profile/tier
  without previews). `ux` and `adversarial` are backward-compatible aliases that
  disable the matching default audit id when `false`; `e2e` and `coverage` toggle
  the test/check paths; `complexityRounds` maps immutable plan complexity
  (`simple`, `medium`, `complex`) to the deterministic audit+review round budget
  (default `{ "simple": 1, "medium": 2, "complex": 3 }`); `reviewRounds` is a
  fallback budget when a run has no `complexity` recorded. Audits themselves are
  configured in `.audits`; no built-in audit is
  mandatory by default (an audit can opt in with `mandatory: true`).
- `governance.ruleEdits` — `forbid` (default: the floor scan fails any edit to
  protected files or agent-protected paths) or `flag-for-human` (the floor
  reports `rule-edit-for-review` without failing; handoff labels the PR
  `governance.rulesLabel` when the codehost adapter supports `pr.label`, else
  prints the label to apply manually). `governance.rulesLabel` defaults to
  `needs-human-rules-review`.
- `tickets` — tracker label vocabulary and closing pattern.
- `environment` — explicit split into two roles:
  - `environment.dev.mode` — `compose` (per-worktree Docker Compose stack),
    `custom` (per-worktree custom adapter), or `none`.
  - `environment.preview.mode` — `dev` (reuses the worktree's isolated `dev`
    environment, resetting its state on `provision --role preview`),
    `ephemeral` (per-branch/PR environment), `pool` (multiple pooled
    environments behind `lease`/`release`), or `none`.
  - `environment.preview.availableAt` — `worktree` (available immediately at
    launch) or `draft-pr` (created after push/draft PR). `baseline.sh` defers
    `unit` when `dev.mode=none`, `unit.needsEnv != "none"`, and
    `preview.mode != "none"`.
  - `environment.preview.teardownOnFinish` — opts into tearing down the
    worktree/preview environment when a run finishes (aborts always tear down
    unless `--keep-env` is passed).
  - `environment.checks`, `checkMap`, `docsOnlyCheck`, `urlPattern` — logical
    preview check names, provider mapping, docs-only skip check, URL pattern.
- `quality` — `allowlistFile`, `coverageScript`, `protectedFiles`,
  `agentProtectedPaths`, `strictTypeScript`, `semgrepConfig`,
  `allowedSuppressions` (`{id, allow:[codes], requireComment}` matching pack
  suppression ids and codes, e.g. `python.noqa` code `PLC0415`), and optional
  `performance` budget (a `doc` path plus numeric metrics). Path classes live
  in resolved `paths.*` (packs + manifest override).
- `agents.extraSkills` — repository skill names rendered as extra allowed skill
  entries in the rendered agents (reviewers stay skill-free).
- `audits` — modular list of parallel read-only audit stages (`{id, skill?, instructions?, enabled?, blocking?, mandatory?, description?}`), each run as an independent `stage-worker` subagent. Defaults to four built-in audits (`security`, `adversarial`, `ux`, `code-simplification`). Overriding `audits` in `.agents/sdlc.json` replaces the list, so any built-in audit (including `security`) can be removed, disabled (`enabled: false`), or switched to advisory (`blocking: false`), and new audits can be added by defining an entry plus either a `skill` name or a repo-relative Markdown `instructions` file. `id` must match `^[a-z0-9][a-z0-9-]*$` and must not collide with the 9 core non-audit stages (`intake`, `plan`, `implement`, `check`, `test`, `review`, `preview`, `smoke`, `pr`). `blocking` defaults to `true` (`pass` or reasoned `skip` required at handoff; `false` is advisory and allows `fail` at handoff). `mandatory` defaults to `false` (`true` forbids `skip`).
- `models` — per-role OpenCode model IDs (`sdlcAgent`, `batchDependencyResolver`,
  `implementationPlanner`, `implementer`, `stageWorker`, `arbiter`, `reviewers`).
  `implementationPlanner` optionally sets the `implementation-planner` subagent
  model (`sdlc-intake` + `sdlc-plan`, defaults to `implementer`). `stageWorker`
  optionally sets the `stage-worker` subagent model (audits and delivery,
  defaults to `implementer`). `arbiter` optionally sets the `review-arbiter`
  subagent model; when unset it prefers `batchDependencyResolver`, then
  `sdlcAgent`, if that model differs from the implementer and every reviewer,
  and otherwise falls back to the first configured reviewer model (which shares
  that reviewer's family). An explicit `models.arbiter` must
  differ from the implementer and every reviewer. `reviewers` is a list of
  `{name, model}` entries or a legacy object map; `minReviewers` defaults to 2.
  A reviewer entry may set `family` (the model's vendor, e.g. `openai`,
  `anthropic`, `google`, `zhipu`); when unset, doctor derives it from the model
  name (the part after the provider prefix, e.g. `gpt-*` → openai, `claude*` →
  anthropic, `gemini*` → google, `glm*` → zhipu). Provider (the `github-copilot/`,
  `azure/` or `openrouter/` prefix) is not a family: the same family can be served
  by several providers. All configured families are dispatched, and
  `verify-reviews.sh` requires at least `minReviewers` valid family reports at
  the reviewed head (missing families are reported). Doctor enforces presence,
  distinct reviewer models, distinct reviewer families, that no reviewer shares
  the implementer model or family, and that a configured arbiter is independent
  of the implementer and reviewers by model. `sdlc render-agents` writes
  `.opencode/agents/*.md` from pipeline templates and these values.

Credentials never belong in this file.
