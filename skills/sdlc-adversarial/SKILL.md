---
name: sdlc-adversarial
description: Use when the feature can be attacked: tenancy, input, concurrency, money, time/locale, files or limits.
disable-model-invocation: true
---

# Adversarial

Your job is to make this feature fail. Every attempt must be reproducible by a
human from the command line. No speculation, no unseeded fuzzing. Reproduce an
intermittent attempt twice before recording it; verify an existing fix by
running the probe before writing a new one. For money, credits or concurrency
paths, consider a statechart or formal check for the invariant in `sdlc-plan`.

Check `.gates.adversarial` in `.agents/sdlc.json`: when it is `false`, write
`status: skip` with that reason and stop.

## Scope

Derive the attack plan from the diff and `plan.md`'s attack surface. Attack only
the functionality under development — not a generic matrix, not the whole app.

Families to consider, and only those the change exposes:

- **Tenancy / authz** — mandatory for any tenant-scoped route.
- **Input / validation** — empty, oversized, unicode, wrong content-type,
  boundary numbers, injection strings, PII in errors.
- **State / concurrency / idempotency** — double submit, parallel writes to the
  same resource, expiry race, duplicate webhook delivery, replay.
- **Money / credits** — negative or zero amounts, double debit, refund above
  charge, plan-limit bypass.
- **Time / locale** — DST boundaries, timezone mismatch, past/future limits,
  national-id/checksum validation.
- **Files / URLs** — oversized or wrong type, signed-URL expiry and reuse, path
  traversal.
- **Rate limits / enumeration** — only where the spec names a limit.

## Every attempt is a program

```sh
bash .agents/pipeline/scripts/new-probe.sh <issue> <slug>
# edit the generated .agent/<issue>/adversarial/<nn>-<slug>.sh with fixed inputs
bash .agents/pipeline/scripts/run-probe.sh <issue> <probe.sh>
```

`run-probe.sh` captures stdout/stderr and the exit code into
`<probe>.out` and `<probe>.result.json`. The exit code sets the verdict
(0 `held`, 1 `broke`, anything else `inconclusive`). Override it only when you
have read the output and can justify it:

```sh
bash .agents/pipeline/scripts/verdict.sh <probe>.result.json broke "cross-tenant read returned 200"
```

- `held` — the system defended itself.
- `broke` — a real defect: assertion violated, 5xx, cross-tenant data, corrupted
  state, duplicate side effect.
- `inconclusive` — the attempt did not prove anything (bad fixture, missing
  seed). Resolve it or report it; never drop it silently.

Record every attempt, including the ones that held. The evidence table is the
point.

## When it breaks

1. Reduce to a minimal repro.
2. Hand the implementer the exact command and expected/observed output.
3. The fix must add that case to the permanent test suite (`sdlc-test`), not
   just patch the probe.
4. Re-run the family. A test-only follow-up re-runs only the affected test or
   probe at its new head; it does not reopen review after a pass. Cap: 2
   attempts per family, 3 families, then blocked.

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

Record the gate from the script:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> adversarial pass \
  --artifact .agent/<issue>/reports/adversarial.md
```

## Gate

`pass` only when every applicable family and every changed route meets the
floor, every recorded attempt has a verdict, and every break has a regression
test in the permanent suite.
