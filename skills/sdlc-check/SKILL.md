---
name: sdlc-check
description: Use when a slice is done or the tree is ready for the static gate: typecheck, lint, format, build, coverage.
disable-model-invocation: true
---

# Check

> Stage addendum: if `docs/agents/stages/check.md` exists, read it before acting; it owns repo-specific rules for this stage.

Two modes: **fast** after every slice, **full** once when implementation is
done. Read the exit code and the first actionable line of output.

## Fast

The one definition of the fast tier (`sdlc-implement` calls it per slice). Read
resolved commands with `.agents/pipeline/bin/sdlc config resolve` (or
`config get .commands.<key>`); command entries may be strings or
`{id, run, targets, targetsFrom, needs}`:

- every entry in `.commands.static` (or legacy `.commands.typecheck` when
  static is absent)
- `.commands.lintChanged` (else the lint entry in `.commands.static`)
- `.commands.unit` for the touched modules (substitute `targets` with touched
  labels/modules), plus the affected `.commands.integration` subset when the
  slice touches the DB or an API route
- `.commands.deadCode` when defined

Red ⇒ fix before committing. No report for fast runs.

## Full

In order, failing fast, each captured with
`evidence.sh <issue> <slug> --category <cat> --command-id <id> -- <command>`
(`category` = `static|unit|integration|e2e|build|...`):

1. every entry in `.commands.static` (typecheck/lint/format checks configured
   by the stack packs — e.g. `django-check`, `migrations`, `openapi`, `ruff`,
   `mypy`)
2. `.commands.formatCheck` when defined as a separate key
3. `.commands.build` — same artifact shape CI builds
4. `.commands.dependencyAudit` — no new high/critical advisory
5. `.commands.deadCode` — no unreferenced production module
6. `.commands.coverageChanged` when `.gates.coverage` — changed lines ≥ project
   threshold (default 80 %)
7. `.commands.architecture` — allowed module dependencies
8. `bash .agents/pipeline/scripts/security-scan.sh` — secrets, gitleaks/Semgrep
9. `bash .agents/pipeline/scripts/ui-values.sh` when configured UI paths
   changed — tokens only (templates/static JS included when the Django /
   vanilla-js packs select them)
10. `bash .agents/pipeline/scripts/quality-scan.sh` — the floor driven by the
    resolved stack packs: added suppressions (with `quality.allowedSuppressions`
    exceptions), skipped/deleted tests, removed assertions, test sleeps, stubs
    and empty catches, allowlist/threshold/protected-file edits, agent rule
    edits (or `rule-edit-for-review` under `governance.ruleEdits:
    flag-for-human`), snapshot baselines, destructive migrations. A finding is a
    gate failure, not a style opinion; `handoff.sh` re-runs it.
11. `.agents/pipeline/bin/sdlc check run --stage full` — core, selected-pack
    and `.agents/checks/*` consumer checks together. Each check prints findings
    JSON per `contracts/checks.md`; a tooling failure is `blocked`.

A missing required category is a `doctor` failure unless the manifest has a
`waivers.<category>` reason; a missing optional command is `skip` with that
reason.

An optional step without a command is `skip` with that reason. A required tool
or command that is missing is `blocked` (`AGENTS.md` may record it `deferred`);
never estimate or substitute.

## Dependency changes

When the manifest or lockfile changed: one dependency per change
(`scripts/dep-guard.sh` refuses bulk bumps and unallowlisted install hooks);
install with lifecycle scripts disabled; check release age, provenance and
typosquatting; read the changelog (and migration notes for a major); never
hand-edit the lockfile — regenerate it with `.commands.install`. Stack-pack
extractors normalize manifest/lockfile changes into one shape; `dep-guard.sh`
refuses bulk additions, lockfile-only changes and unallowlisted install hooks.
List each bump in `check.md` with the changelog checked.

## Write

`.agent/<issue>/reports/check.md`:

```markdown
**Status:** pass | fail | blocked

| Step | Command | Result |
|------|---------|--------|

## Failures
- <step>: <first actionable line of output>
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> check pass \
  --artifact .agent/<issue>/reports/check.md
```

`pass` only when every step ran and passed (or is a reasoned skip). A `blocked`
step stops the pipeline.
