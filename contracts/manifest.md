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

```json
{
  "version": 1,
  "profile": "web-app",
  "baseBranch": "main",
  "rendering": "spa",
  "stack": { "packs": ["typescript", "node", "react-spa", "postgres"] },
  "domain": { "isolation": "tenant", "roles": [] },
  "docs": {
    "agents": "docs/agents",
    "specs": ["docs"],
    "glossary": "CONTEXT.md",
    "adrs": "docs/adr"
  },
  "commands": {
    "install": "bun install",
    "static": [
      { "id": "typecheck", "run": "bun run typecheck" },
      { "id": "lint", "run": "bun run lint" },
      { "id": "format", "run": "bun run format:check" }
    ],
    "lintChanged": "bun run lint",
    "unit": { "id": "unit", "run": "bun run test", "targets": "{targets}", "targetsFrom": "typescript" },
    "integration": { "id": "integration", "run": "bun run test:integration" },
    "e2e": { "id": "e2e", "run": "bun run test:e2e" },
    "e2eList": { "id": "e2eList", "run": "bun run test:e2e -- --list" },
    "build": { "id": "build", "run": "bun run build" },
    "coverageChanged": "bun run coverage:changed",
    "dependencyAudit": { "id": "dependencyAudit", "run": "bun run audit:deps" },
    "prePush": "bun run pre-push"
  },
  "tools": { "postgres": "pg_isready -q" },
  "gates": {
    "ux": true, "smoke": true, "e2e": true,
    "adversarial": true, "coverage": true, "reviewRounds": 5
  },
  "governance": { "ruleEdits": "forbid", "rulesLabel": "needs-human-rules-review" },
  "tickets": {
    "readyLabel": "ready-for-agent",
    "needsInfoLabel": "needs-info",
    "closingPattern": "closes[[:space:]]+#{{issue}}([^0-9]|$)"
  },
  "environment": {
    "tier": "ephemeral",
    "checks": ["preview/deploy", "preview/seed", "preview/e2e"],
    "docsOnlyCheck": "preview/docs-only",
    "checkMap": { "preview/deploy": "Preview / deploy" },
    "teardownOnFinish": false
  },
  "quality": {
    "allowlistFile": "scripts/audit-allowlist.json",
    "coverageScript": "scripts/coverage-changed.ts",
    "protectedFiles": ["AGENTS.md", ".github/rulesets/main.json"],
    "agentProtectedPaths": [".agents/**", ".github/**", ".opencode/**"],
    "strictTypeScript": false,
    "allowedSuppressions": [
      { "id": "python.noqa", "allow": ["PLC0415"], "requireComment": true }
    ]
  },
  "agents": { "extraSkills": ["my-repo-skill"] },
  "models": {
    "orchestrator": "provider/model-a",
    "planner": "provider/model-a",
    "implementer": "provider/model-b",
    "minReviewers": 2,
    "reviewers": [
      { "name": "reviewer-a", "model": "provider-review-a/model-a" },
      { "name": "reviewer-b", "model": "provider-review-b/model-b" }
    ]
  }
}
```

## Fields

- `version` — manifest schema version; currently `1`.
- `profile` — pipeline product mold: `web-app` (all gates), `api-service`
  (no UX/smoke-browser by default), `library` / `cli` (no preview; UX, smoke,
  e2e disabled; `environment.tier` defaults to `none`).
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
  be a string or `{id, run, targets, targetsFrom, needs}`: `targets` names the
  placeholder replaced by touched targets in the fast tier, `targetsFrom`
  names the resolver strategy, `needs` lists tool probes in `tools`.
  Optional commands: `install`, `lintChanged`, `formatCheck`, `integration`,
  `e2e`, `e2eList`, `coverageChanged`, `dependencyAudit`, `deadCode`,
  `architecture`, `performanceSample`, `prePush`, `mutation`.
  Skills never hardcode a toolchain; they read resolved commands.
- `tools` — probe commands keyed by tool name; `doctor` runs every probe named
  by a command `needs` and fails clearly when the tool is missing.
- `gates` — mandatory stages are enforced (intake, plan, implement, check, test
  core, review, security, preview environment, PR/handoff). `ux`, `smoke`,
  `e2e`, `adversarial`, `coverage` toggle optional stages; `reviewRounds` is
  the max review-round budget (default 5).
- `governance.ruleEdits` — `forbid` (default: the floor scan fails any edit to
  protected files or agent-protected paths) or `flag-for-human` (the floor
  reports `rule-edit-for-review` without failing; handoff labels the PR
  `governance.rulesLabel` when the codehost adapter supports `pr.label`, else
  prints the label to apply manually). `governance.rulesLabel` defaults to
  `needs-human-rules-review`.
- `tickets` — tracker label vocabulary and closing pattern.
- `environment.tier` — `ephemeral` (per-PR environment), `leased` (shared
  environment behind a lease; adapter must implement `lease`/`release`),
  `local` (agent-host stack) or `none` (no preview; environment adapter is
  optional). `environment.checks` are logical preview check names; `checkMap`
  maps each logical name to the provider's check name; `docsOnlyCheck` marks an
  intended docs-only skip. `teardownOnFinish` opts into tearing down the
  preview when a run finishes (leases are always released best-effort).
- `quality` — `allowlistFile`, `coverageScript`, `protectedFiles`,
  `agentProtectedPaths`, `strictTypeScript`, `semgrepConfig`,
  `allowedSuppressions` (`{id, allow:[codes], requireComment}` matching pack
  suppression ids and codes, e.g. `python.noqa` code `PLC0415`), and optional
  `performance` budget (a `doc` path plus numeric metrics). Path classes live
  in resolved `paths.*` (packs + manifest override).
- `agents.extraSkills` — repository skill names rendered as extra allowed skill
  entries in the implementer/orchestrator/planner agents (reviewers stay
  skill-free).
- `models` — per-role OpenCode model IDs. `reviewers` is a list of
  `{name, model}` entries or a legacy object map; `minReviewers` defaults to 2.
  Doctor enforces presence, distinct reviewer models, distinct provider
  families and that no reviewer shares the implementer model.
  `sdlc render-agents` writes `.opencode/agents/*.md` from pipeline templates
  and these values.

Unknown or misspelled manifest keys are rejected by `sdlc doctor`. Credentials
never belong in this file.
