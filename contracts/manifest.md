# Project manifest

Every consumer repository has `.agents/sdlc.json` at its root. It is the only
machine-readable project configuration the pipeline reads; prose repo rules
and domain knowledge stay in `AGENTS.md`, specs, `CONTEXT.md`, and ADRs.

```json
{
  "version": 1,
  "profile": "web-app",
  "baseBranch": "main",
  "docs": {
    "agents": "docs/agents",
    "specs": ["docs"],
    "glossary": "CONTEXT.md",
    "adrs": "docs/adr"
  },
  "commands": {
    "install": "bun install",
    "typecheck": "bun run typecheck",
    "lint": "bun run lint",
    "lintChanged": "bun run lint",
    "formatCheck": "bun run format:check",
    "build": "bun run build",
    "unit": "bun run test",
    "integration": "bun run test:integration",
    "e2e": "bun run test:e2e",
    "e2eList": "bun run test:e2e -- --list",
    "coverageChanged": "bun run coverage:changed",
    "dependencyAudit": "bun run audit:deps",
    "prePush": "bun run pre-push"
  },
  "gates": {
    "ux": true,
    "smoke": true,
    "e2e": true,
    "adversarial": true,
    "coverage": true,
    "reviewRounds": 5
  },
  "tickets": {
    "readyLabel": "ready-for-agent",
    "needsInfoLabel": "needs-info"
  },
  "environment": {
    "checks": ["preview/deploy", "preview/seed", "preview/e2e"],
    "docsOnlyCheck": "preview/docs-only",
    "urlPattern": "^https://pr-{{pr}}\\.preview\\.example\\.com$"
  },
  "quality": {
    "allowlistFile": "scripts/audit-allowlist.json",
    "coverageScript": "scripts/coverage-changed.ts",
    "protectedFiles": ["AGENTS.md", ".github/rulesets/main.json"]
  },
  "models": {
    "orchestrator": "openrouter/qwen/qwen4-35b-a3b",
    "planner": "openrouter/qwen/qwen4-35b-a3b",
    "implementer": "openrouter/deepseek/deepseek-v4.1-flash-1214",
    "reviewers": {
      "glm": "openrouter/z-ai/glm-5.3-flash",
      "haiku": "claude-agent/haiku",
      "qwen": "openrouter/qwen/qwen4-35b-a3b"
    }
  }
}
```

## Fields

- `version` — manifest schema version; currently `1`.
- `profile` — pipeline product mold; currently `web-app` (a deployable web
  application with a backend and a UI). The stack itself enters only through
  `commands` and the consumer's adapters.
- `baseBranch` — default branch used for diffs, stack bases, and handoff
  checks. Defaults to `main`.
- `docs` — where effective docs live. Every `docs/agents/<file>` resolves to
  the consumer file when present, otherwise to
  `.agents/pipeline/templates/docs/agents/<file>`. `docs.prTemplate` optionally
  names the PR body template (default `.github/pull_request_template.md`, then
  the pipeline template).
- `commands` — named shell commands. Required: `typecheck`, `lint`, `unit`,
  `build`. Optional by gate: `install`, `lintChanged`, `formatCheck`,
  `integration`, `e2e`, `e2eList`, `coverageChanged`, `dependencyAudit`,
  `deadCode`, `performanceSample`, `prePush`. Skills never hardcode a language
  toolchain; they read these.
- `gates` — mandatory stages are always enforced (intake, plan, implement,
  check, test core, review, security, preview environment, PR/handoff).
  `ux`, `smoke`, `e2e`, `adversarial`, `coverage` toggle optional stages;
  `reviewRounds` is the maximum review rounds (default 5). A disabled stage is
  recorded `skip` with a reason, never a silent pass. The mandatory stages
  (intake, plan, implement, check, test, security, review, pr) are never
  skipped; an honest stop is `blocked`.
- `tickets` — tracker label vocabulary. Defaults: `ready-for-agent`,
  `needs-info`. `closingPattern` is an extended regular expression checked
  against the PR body with `{{issue}}` replaced by the ticket id; default
  `closes[[:space:]]+#{{issue}}([^0-9]|$)`.
- `environment` — check names the preview wait contract requires, the marker
  check for an intended docs-only skip, and an optional URL pattern with
  `{{pr}}` substituted by the PR number. The concrete URL lookup lives in the
  environment adapter.
- `quality` — optional paths for the floor scan. When omitted, the floor scan
  uses the pipeline defaults and skips absent files. `quality.performance`
  optionally holds the interaction-performance budget (a `doc` path plus numeric
  metrics such as `clickToShellMs`, `lcpMs`, `inpMs`, `clientGzipGrowthBytes`,
  `dataRoundTrips`; project-specific keys are allowed). `quality.strictTypeScript`
  (default `false`) also flags new `as` casts, non-null assertions and
  `console.log/debug/info`. `quality.agentProtectedPaths` (default
  `.agents/**`, `.github/**`, `.opencode/**`) are paths an agent must not edit;
  a diff touching them fails the floor scan for a human. `quality.semgrepConfig`
  optionally names a Semgrep config used by `scripts/security-scan.sh`.
- Unknown or misspelled manifest keys are rejected by `sdlc doctor` rather than
  silently falling back to defaults. `commands.deadCode`, `commands.architecture`,
  `commands.performanceSample` and `commands.dependencyAudit` are optional steps
  run by the full check when defined.
- `models` — per-role OpenCode model IDs. Agents are owned by the pipeline;
  `sdlc render-agents` writes `.opencode/agents/*.md` from pipeline templates
  and these values. Reviewer models must differ from the implementer model.
- `adapters` — optional map of capability → executable path overriding the
  conventional `.agents/adapters/<capability>` path.

Credentials never belong in this file; adapters read them from the
environment documented by each adapter.
