---
name: sdlc-adversarial
description: Use when the feature can be attacked: tenancy, input, concurrency, money, time/locale, files or limits.
disable-model-invocation: true
---

# Adversarial

Make this feature fail. Skip (`skip --reason "no attack surface in diff"`) when
the diff exposes no routes, untrusted input, concurrency, money, files, or
limits. Every attempt must be reproducible by a human from the command line: no
speculation, no unseeded fuzzing. Reproduce an intermittent attempt twice
before recording it. Do **not** run the unit/integration test suite here (the
implementer runs `sdlc-test` before dispatching audits and after fixing breaks);
execute only targeted probes via `run-probe.sh`.

## Scope

Derive the attack plan from the diff and `plan.md`'s attack surface. Attack only
the functionality under development — not a generic matrix or the whole app.
Families, only those the change exposes: **isolation/authz** (mandatory for
any route behind `.domain.isolation`), **input/validation**, **state /
concurrency / idempotency**, **money/credits**, **time/locale**, **files/URLs**,
**rate limits/enumeration** (only where the spec names a limit).

## Every attempt is a program

```sh
bash .agents/pipeline/scripts/new-probe.sh <issue> <slug>
# edit .agent/<issue>/adversarial/<nn>-<slug>.sh with fixed inputs
bash .agents/pipeline/scripts/run-probe.sh <issue> <probe.sh>
```

`run-probe.sh` captures stdout/stderr and the exit code into `<probe>.out` and
`<probe>.result.json`. Exit `0` = `held`, `1` = `broke`, else `inconclusive`.
Override only after reading the output:

```sh
bash .agents/pipeline/scripts/verdict.sh <probe>.result.json broke "cross-tenant read returned 200"
```

`broke` is a real defect (assertion violated, 5xx, cross-tenant data, corrupted
state, duplicate side effect); `inconclusive` proved nothing — resolve or report
it, never drop it. Record every attempt, held ones included.

## When it breaks

1. Reduce to a minimal repro; hand the implementer the exact command and
   expected/observed output, naming the underlying invariant or branch class to
   fix (not just the single probe input).
2. The fix addresses the whole invariant/branch class and adds regression cases
   to the permanent suite (`sdlc-test`), not just the probe.
3. Re-run the family. **Cap: 2 re-audit attempts per family, 3 families total,
   then `blocked`.** Persist the cumulative count in `reports/adversarial.md`
   under `## Family attempts` (`<family>: <n>/2`) across fresh `stage-worker`
   re-runs — read the prior report's count before incrementing; never reset to
   `1/2` on a re-run. Once a family hits `2/2` and still breaks, stamp
   `blocked` and escalate to the parent/human instead of looping.

## Floor

- Every changed route: ≥ 1 authz attempt and ≥ 1 input attempt.
- Every applicable family: ≥ 1 attempt.
- No route in the diff may be absent from the plan.

## Write

`.agent/<issue>/reports/adversarial.md`:

```markdown
**Status:** pass | fail | blocked

| # | Family | Attempt | Expected | Observed | Verdict | Evidence |
|---|--------|---------|----------|----------|---------|----------|

## Breaks fixed
- <attempt>: <fix commit> · regression test `<name>`
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> adversarial pass \
  --artifact .agent/<issue>/reports/adversarial.md
```

`pass` only when every applicable family and changed route meets the floor,
every attempt has a verdict, and every break has a regression test in the
permanent suite.
