---
name: sdlc-check
description: Use when a slice is done or the tree is ready for the static gate: typecheck, lint, format, build, coverage.
disable-model-invocation: true
---

# Check

Two modes. `--fast` after every slice; full once, when implementation is done.

Every result in the report is the output of the exact command run in this
session. A previous green run, a different command, a partial check, or another
agent's report is not evidence. Read the exit code and the first actionable
line of output.

## Fast

This is the one definition of the fast tier; `sdlc-implement` calls it after
every slice. Exact commands from `.agents/sdlc.json` `commands` (mirrored in
`AGENTS.md` §Commands):

- `.commands.typecheck`
- `.commands.lintChanged` (or `.commands.lint`), changed files only when the
  tool supports it

Red ⇒ fix before committing. Do not record a report for fast runs; they are
part of the implement loop.

## Full

Run, in this order, failing fast:

1. `.commands.typecheck`
2. `.commands.lint` (whole tree)
3. `.commands.formatCheck`
4. `.commands.build` (production build)
5. `.commands.dependencyAudit`
6. `.commands.deadCode` (when defined; when absent, record the step `skip` with
   that reason) — fails on unreferenced production modules
7. `.commands.coverageChanged` (when `.gates.coverage` is true; when false,
   record the coverage step `skip` with that reason)
8. `.commands.architecture` (when defined) — design-guard tests for allowed
   module dependencies and project conventions
9. `scripts/security-scan.sh` — diff secret patterns (redacted), gitleaks and
   Semgrep when installed; an installed scanner that fails is a tooling failure,
   never a silent pass
10. `scripts/ui-values.sh` when the diff touches UI files — raw colour literals
    and arbitrary pixel values added to UI files fail (tokens only)
11. forbidden-pattern scan:

```sh
bash .agents/pipeline/scripts/quality-scan.sh   # defaults to origin/<baseBranch>
```

The scan fails on any newly added `@ts-ignore`, `@ts-expect-error`, `@ts-nocheck`,
`eslint-disable`, `as any`, `.skip(`, `.only(`, `xit(`, `xdescribe(`, or
"allow" comment. A suppression added by this diff is a gate failure, not a
style opinion.

The same scan also fails on a stub or empty `catch {}` added to source; on a
newly added `sleep()`/`waitForTimeout()` in tests; on assertions removed from a
test file that still exists; on a deleted test file; on any new entry in the
configured `.quality.allowlistFile`; on a changed coverage-threshold line; on
any line removed from a configured `.quality.protectedFiles` path; on changes
to `.quality.agentProtectedPaths` (the agent changing its own rules); on a
visual snapshot baseline changed without a human; on destructive migration
statements (`DROP`, `RENAME`, `SET NOT NULL`, non-concurrent `CREATE INDEX`).
Findings print `file:line` and the rule name only — never the matched text.
`handoff.sh` re-runs the scan against the ticket's base, so this stamp is never
the only check.

Capture the run with `.agents/pipeline/scripts/evidence.sh <issue> <slug> -- <command>`
(one entry per step). The report then cites head-stamped output, not a
hand-written summary.

## Delta discipline

The full gate runs once at the source head. After it:

- docs/evidence-only delta → no re-run; `verify-handoff.sh` accepts the
  existing stamps;
- test-only delta → re-run only the affected test tier and changed-file
  static checks, and record the test command with `evidence.sh` at the new
  head; do not re-run the full build/audit or the deep stages;
- source change → run the full gate again.

## Dependency changes

If the diff touches the dependency manifest or lockfile:

- One dependency per change. A bulk bump is refused; split it. `scripts/dep-guard.sh`
  runs over the diff and fails a bulk addition or a new dependency with install
  hooks that is not human-allowlisted.
- Install with lifecycle scripts disabled (`--ignore-scripts`) and commit the
  package-manager policy; review new dependencies for release age, provenance
  and typosquatting — advisory audits do not see a freshly malicious package.
- Read the changelog for every bumped package, and the migration notes for any
  major version. Semver is a promise the maintainer may not have kept.
- Review the lockfile diff for transitive changes. Never hand-edit the lockfile;
  regenerate it with `.commands.install` when defined.
- List each bumped package in `check.md` with the changelog it was checked
  against.

## Hard floors

- Zero new suppressions, skipped tests, or deleted tests.
- Changed-line coverage meets the project threshold (default ≥ 80 %) for new
  logic when `.gates.coverage` is true. A missing command is **blocked** — do
  not estimate; Foundation ownership in `AGENTS.md` may record it `deferred`.
- The full build must produce the same artifact shape CI builds.
- Dependency audit: no new high/critical advisory. Apply the same Foundation
  rule when the profile has no audit command.
- Dead code: no unreferenced production module when `.commands.deadCode` is
  configured; replaced paths are deleted or merged unless a documented external
  consumer keeps them.

## Write

`.agent/<issue>/reports/check.md`:

```markdown
**Status:** pass | fail | blocked

| Step | Command | Result |
|------|---------|--------|
| typecheck | `<.commands.typecheck>` | pass |
| dead code | `<.commands.deadCode>` | pass (or skip: no command) |
| coverage | `<.commands.coverageChanged>` | 91 % changed lines |

## Failures
- <step>: <first actionable line of output>
```

Record the gate from the script, never by hand:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> check pass \
  --artifact .agent/<issue>/reports/check.md
```

## Gate

`pass` only when every step ran and passed. Any `blocked` step (missing
command, missing tool) stops the pipeline: report it, do not substitute.
