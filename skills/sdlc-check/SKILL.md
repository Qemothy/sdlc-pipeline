---
name: sdlc-check
description: Use when a slice is done or the tree is ready for the static gate: typecheck, lint, format, build, coverage.
disable-model-invocation: true
---

# Check

Two modes: **fast** after every slice, **full** once when implementation is
done. Read the exit code and the first actionable line of output.

## Fast

The one definition of the fast tier (`sdlc-implement` calls it per slice):

- `.commands.typecheck`
- `.commands.lintChanged` (else `.commands.lint`)
- `.commands.unit` for the touched modules, plus the affected
  `.commands.integration` subset when the slice touches the DB or an API route
- `.commands.deadCode` when defined

Red ⇒ fix before committing. No report for fast runs.

## Full

In order, failing fast, each captured with `evidence.sh`:

1. `.commands.typecheck`
2. `.commands.lint` (whole tree)
3. `.commands.formatCheck`
4. `.commands.build` — same artifact shape CI builds
5. `.commands.dependencyAudit` — no new high/critical advisory
6. `.commands.deadCode` — no unreferenced production module
7. `.commands.coverageChanged` when `.gates.coverage` — changed lines ≥ project
   threshold (default 80 %)
8. `.commands.architecture` — allowed module dependencies
9. `bash .agents/pipeline/scripts/security-scan.sh` — secrets, gitleaks/Semgrep
10. `bash .agents/pipeline/scripts/ui-values.sh` when UI files changed — tokens only
11. `bash .agents/pipeline/scripts/quality-scan.sh` — the floor: added
    suppressions, skipped/deleted tests, removed assertions, test sleeps, stubs
    and empty catches, allowlist/threshold/protected-file edits, agent edits to
    its own rules, snapshot baselines, destructive migrations. A finding is a
    gate failure, not a style opinion; `handoff.sh` re-runs it.

An optional step without a command is `skip` with that reason. A required tool
or command that is missing is `blocked` (`AGENTS.md` may record it `deferred`);
never estimate or substitute.

## Dependency changes

When the manifest or lockfile changed: one dependency per change
(`scripts/dep-guard.sh` refuses bulk bumps and unallowlisted install hooks);
install with lifecycle scripts disabled; check release age, provenance and
typosquatting; read the changelog (and migration notes for a major); never
hand-edit the lockfile — regenerate it with `.commands.install`. List each bump
in `check.md` with the changelog checked.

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
