---
name: sdlc-check
description: Use when a slice is done or the tree is ready for the static gate: typecheck, lint, format, build, coverage.
disable-model-invocation: true
---

# Check

Two modes: **fast** after every slice, **full** once when implementation is
done. Read the exit code and the first actionable line of output. Commands and
shapes live in `contracts/manifest.md`; read resolved values with
`.agents/pipeline/bin/sdlc config resolve`.

## Fast

- every entry in `.commands.static` (or legacy `.commands.typecheck`)
- `.commands.lintChanged` (else the lint entry in `.commands.static`)
- `.commands.unit` for the touched modules (substitute `targets`), plus the
  affected `.commands.integration` subset when the slice touches the DB or an
  API route
- `.commands.deadCode` when defined

Red ⇒ fix before committing. No report for fast runs.

## Full

In order, failing fast, each captured with
`evidence.sh <issue> <slug> --category <cat> --command-id <id> -- <command>`:

1. every entry in `.commands.static`
2. `.commands.formatCheck` when defined as a separate key
3. `.commands.build` — same artifact shape CI builds
4. `.commands.dependencyAudit`
5. `.commands.deadCode`
6. `.commands.coverageChanged` when `.gates.coverage` — changed lines ≥ project
   threshold (default 80 %)
7. `.commands.architecture`
8. `bash .agents/pipeline/scripts/security-scan.sh`
9. `bash .agents/pipeline/scripts/ui-values.sh` when configured UI paths changed
10. `bash .agents/pipeline/scripts/quality-scan.sh` — any finding fails the gate;
    `handoff.sh` re-runs it
11. `.agents/pipeline/bin/sdlc check run --stage full` — core, pack and
    consumer checks; a tooling failure is `blocked`

What each script detects is in `docs/rule-enforcers.md` and its usage. Any
unconfigured command is `skip` with reason `"not configured"`. Never estimate
or substitute. `evidence.sh` and `sdlc check run` source `.runtime/env.sh` when
present; source it yourself for direct fast-tier shell commands.

## Dependency changes

When the manifest or lockfile changed: one dependency per change; install with
lifecycle scripts disabled; check release age, provenance, changelog and
typosquatting; regenerate the lockfile with `.commands.install` (never
hand-edit). `scripts/dep-guard.sh` refuses the rest. List each bump in
`check.md` with the changelog checked.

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
