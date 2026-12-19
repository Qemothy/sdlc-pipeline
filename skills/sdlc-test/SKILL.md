---
name: sdlc-test
description: Use when behaviour needs proof: unit, integration with RLS, API contract, or e2e coverage.
disable-model-invocation: true
---

# Test

Tests prove the acceptance criteria; they are not a coverage ritual. The
per-slice fast tier is in `sdlc-check`; this skill is the full pass.

## Test honesty

- Expected values come from the spec or a worked example, never recomputed the
  way the implementation does.
- Test through the public interface at the seams the plan named.
- Mock only real boundaries (network providers, payment, email); never mock the
  data layer for a tenancy assertion.
- Deterministic, condition-based waits (no sleeps); a flaky test is a failure:
  fix or delete it, never retry-until-green. Never delete uncommitted or
  untracked files while cleaning up.
- Test names use `CONTEXT.md` vocabulary.

## Levels

1. **Unit** (`.commands.unit`) — pure logic, boundaries, error paths.
2. **Integration** (`.commands.integration`) against the real data layer. For
   every change behind `domain.isolation` at least one test asserts *no data*
   across the configured boundary, not just a 403 (also wrong role,
   missing/expired token, owner-only).
3. **API contract** — every touched endpoint: status, shape, auth failures, and
   the error **body** for each documented error status. Validation lives in one
   layer; pin the body the client sees.
4. **E2E** (`.commands.e2e`) — the changed browser flows. Removing a route or
   field updates every walk that named it in the same commit. `.commands.e2eList`
   proves a walk compiles, not that it passes. `.gates.e2e: false` ⇒ record the
   level `skip`. Native/API-only profiles use the integration/contract tier.

The deterministic interaction guard (`contracts/interaction-performance.md`) is
owned here and must run in CI or a required preview check.

## Mutation probe

On a clean committed tree, for each condition this change adds (prefer those
the ACs name): invert it (`!`, `&&`↔`||`, `<`↔`<=`), run the tests that name it,
expect red, then `git checkout -- <file>` and confirm the tree is clean. A probe
that stays green is a missing test: add it and probe again. Only this ticket's
changes. When `.commands.mutation` is configured, also run it on changed files.

## Traceability

Every `AC1`…`ACn` appears in the report with a test and a verdict:

```sh
bash .agents/pipeline/scripts/ac-trace.sh <issue> .agent/<issue>/reports/test.md
```

## Write

`.agent/<issue>/reports/test.md` (capture the integration run with
`evidence.sh <issue> test-integration --category integration --command-id <id> -- <command>`;
handoff needs a passing test-category command at the final head for a test-only
delta):

```markdown
**Status:** pass | fail | blocked

| Level | Tests | Result |
|-------|-------|--------|

## AC → test
| AC | Test | Verdict |
|----|------|---------|

## Probes
| Condition (file:line) | Inversion | Test that went red | Verdict |
|-----------------------|-----------|--------------------|---------|
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> test pass \
  --artifact .agent/<issue>/reports/test.md
```

`pass` only when every level ran, every AC has a passing test, every probe went
red, and `ac-trace.sh` exits 0.
