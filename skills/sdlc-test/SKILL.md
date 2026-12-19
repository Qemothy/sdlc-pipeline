---
name: sdlc-test
description: Use when behaviour needs proof: unit, integration with RLS, API contract, or e2e coverage.
disable-model-invocation: true
---

# Test

> Stage addendum: if `docs/agents/stages/test.md` exists, read it before acting; it owns repo-specific rules for this stage.

Tests prove the acceptance criteria; they are not a coverage ritual. The
per-slice fast tier is defined in `sdlc-check`; this skill is the full pass.

## Test honesty

- Test first. If code exists first, delete it and start from the test. RED must
  fail for the right reason (missing behaviour, not a typo or broken fixture).
- Expected values come from the spec or a worked example, never recomputed the
  way the implementation does (a tautological test passes by construction).
- Test behaviour through the public interface, at the seams the plan named.
- Mock only at real boundaries (network providers, payment, email), and a mock
  behaves like the real dependency. Never mock the data layer for a tenancy
  assertion.
- Deterministic: no unseeded randomness, no wall-clock, fixed timezone, unique
  data per test, no order coupling. Wait on a condition, never sleep. Find a
  polluter by running the suspect file alone and with its neighbour; fix the
  fixture, not the order.
- A flaky test is a failure: fix or delete it, never retry-until-green.
- Run the whole suite before calling it done. Never delete uncommitted or
  untracked files while cleaning up.
- Test names use `CONTEXT.md` vocabulary.

## Levels

1. **Unit** (`.commands.unit`) — pure logic, boundaries, error paths.
2. **Integration** (`.commands.integration`) against the real data layer;
   isolation and authorization are proven by the system, not app code. For
   every change behind `domain.isolation` at least one test asserts *no data*
   is returned across the configured boundary, not just a 403 (wrong
   tenant/org/user, wrong role, missing/expired token, owner-only). When
   `domain.isolation=none`, record that level/denial as not applicable.
3. **API contract** — every touched endpoint: status, shape, auth failures, and
   the error **body** for each documented error status. Validation lives in one
   layer (schema + error hook, or a hand check — never both); pin the body the
   client sees.
4. **E2E** (`.commands.e2e`) — the changed browser flows; `sdlc-smoke` reuses
   them on the preview. Removing a route or field updates every walk that named
   it in the same commit. `.commands.e2eList` proves a walk compiles; it is not
   a pass. `.gates.e2e: false` ⇒ record the level `skip`.
   In native/API-only profiles, use the configured integration/contract tier
   (`.commands.integration`) instead of a browser tier.

The deterministic interaction guard (`contracts/interaction-performance.md`) is
owned here and must run in CI or a required preview check; its assertions follow
the manifest's `rendering` (`mpa` = no extra navigation/sequential request;
`spa` = no full-document reload/awaited loader data; `hybrid` = per-surface).

## Mutation probe

On a clean, committed tree, for each condition this change adds (prefer those
the ACs name): invert it (`!`, `&&`↔`||`, `<`↔`<=`), run the tests that name it,
expect red, then `git checkout -- <file>` and confirm `git status` is clean. A
probe that stays green is a missing test: add it and probe again. Only this
ticket's changes. When `.commands.mutation` is configured, also run it on the
changed files.

## Traceability

Every `AC1`…`ACn` appears in the report with a test and a verdict:

```sh
bash .agents/pipeline/scripts/ac-trace.sh <issue> .agent/<issue>/reports/test.md
```

## Write

`.agent/<issue>/reports/test.md` (integration run captured as
`evidence.sh <issue> test-integration --category integration --command-id <id> -- <integration command>` — `verify-handoff.sh` accepts a test-only delta only when a passing unit/integration/e2e/coverage command is recorded at the final head):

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
