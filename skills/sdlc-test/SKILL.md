---
name: sdlc-test
description: Use when behaviour needs proof: unit, integration with RLS, API contract, or e2e coverage.
disable-model-invocation: true
---

# Test

Tests prove the acceptance criteria; they are not a coverage ritual.

## Test honesty

- Write the test before the code. If code exists first, delete it and start
  from the test; a test that passed the first time proves nothing.
- Verify RED fails for the right reason — missing behaviour, not a typo or a
  broken fixture.
- Derive expected values from the spec or a worked example, never by
  recomputing them the way the implementation does. A tautological test passes
  by construction.
- A mock must behave like the real dependency (recorded response, docs, types).
  Mock drift hides bugs.
- Test behaviour through the public interface. If the test breaks when
  internals change but behaviour does not, it is pinned to the implementation.
- Run the whole suite before calling the change done, not only the file you
  touched. A green run proves only the tree it ran on.
- Never delete uncommitted or untracked files while cleaning up; revert only the
  files you deliberately changed.
- Wait on a condition, never `sleep()`/`waitForTimeout()`; a newly added sleep
  in a test fails `quality-scan.sh`. Re-run a fix twice before calling an
  intermittent bug fixed, and verify an existing fix (run the failing test)
  before writing a new one.
- A test that computes its expected value with the code under test is
  tautological; pin a literal or a worked example.
- Agree the seams first: the public boundaries where behaviour is observed.
  Prefer existing seams; one seam is better than many.

Check `.agents/sdlc.json` `gates.e2e`: when it is `false`, record the e2e
level `skip` with that reason instead of pretending it ran.

## Fast (per slice)

- Unit tests for the modules the slice touched. Use `.commands.unit` (and
  `.commands.integration` for the affected subset) from `.agents/sdlc.json` —
  never a guessed toolchain command.
- The affected integration subset when the slice touches the DB or an API
  route.
- Bug work: the regression test must fail before the fix and pass after.

## Full (once, before the deep pass)

1. **Unit** — pure logic, boundary values, error paths (`.commands.unit`).
2. **Integration** — against the project's real data layer
   (`.commands.integration`). Tenancy/authorization is proven by the system,
   not only by application code. Never mock the data layer for a tenancy
   assertion.
3. **API contract** — every endpoint the ticket touched: status codes, shapes,
   error envelope, auth failures. Assert against the spec, not against the
   implementation. Pin the **body**, not just the status: for each documented
   error status, assert the envelope the client receives. A status-only test
   cannot see a contract break.
4. **E2E** — the browser flow for the flows the ticket changes. The same walk
   is reused on the preview in `sdlc-smoke`.
   - Preview-only walks need the seeded preview; the project profile may define
     a pre-review guard for selectors/flows. Run it when removing a route or
     field, and update every walk that named the removed element in the same
     commit.
   - `.commands.e2eList` (when defined) proves the walk compiles and is listed.
     It is not a pass.

## Delta discipline

Owned by `contracts/deltas.md`: after the full test gate, a test-only delta
re-runs only its affected tier at the new head and records the command with
`evidence.sh`; a source change re-runs the full test gate.

## Mutation probe

Green tests show the suite runs, not that it would notice a broken change. After
the full suite passes on a clean, committed tree, probe this change's new
behaviour:

1. Pick one condition the change adds: a guard, a boundary, a negation, a
   branch. Prefer the ones the acceptance criteria name.
2. Invert it in the source: drop a `!`, swap `&&` and `||`, move `<` to `<=`.
3. Run the test(s) that name that behaviour. Expect red.
4. Restore with `git checkout -- <file>` and confirm `git status` is clean.

A probe that stays green is a missing test: add the test that would fail, then
probe again. Probe only this ticket's changes; this is not a repo-wide mutation
score. Never probe on a tree with uncommitted work, because the restore would
discard it. When `.commands.mutation` is configured (for example Stryker scoped
`--since` to changed files), run it on the changed files as a deterministic
back-up; a surviving mutant is a missing test.

## Rules

- If a test leaves state behind for the next one, find the polluter by running
the suspect file alone and then with its neighbour; fix the fixture, not the
order.
- A denial is a test: wrong tenant, wrong role, missing/expired token, owner-only
  route. For every tenant-scoped change, at least one test asserts *no data* is
  returned, not just a 403.
- Deterministic: no unseeded randomness, no wall-clock dependence, fixed
  timezone, unique data per test, no test order coupling.
- Mock only at real boundaries (network providers, payment, email). Everything
  inside the system under test is real.
- Test names use `CONTEXT.md` vocabulary, so a failure reads like the domain.
- Validation lives in one layer. A request body is checked either by its
  declared schema, with the app's error hook turning a failure into the §6.2
  envelope, or by a hand check that returns that envelope. Never both. The test
  pins whichever body the client sees.
- Interaction guards: when an AC or the ticket's `## Interaction performance`
  block depends on immediate pending feedback, in-place updates, or committing
  a route/shell without waiting for data, add a deterministic test (delayed-API
  DOM or browser) proving the structural behaviour and wire it into CI or a
  required preview check — not only a local run. Wall-clock targets belong to
  preview evidence; structural waits belong in deterministic tests.

## Traceability

Every `AC1`…`ACn` from `intake.md` must appear in the report with at least one
test and a verdict. Then check it mechanically:

```sh
bash .agents/pipeline/scripts/ac-trace.sh <issue> .agent/<issue>/reports/test.md
```

It reads the ticket body through the tickets adapter and checks every `ACn`
appears in the report.

## Write

`.agent/<issue>/reports/test.md`:

```markdown
**Status:** pass | fail | blocked

| Level | Tests | Result |
|-------|-------|--------|
| unit | 24 | pass |
| integration | 9 | pass |
| contract | 6 | pass |
| e2e | 3 | pass |

## AC → test
| AC | Test | Verdict |
|----|------|---------|

## Probes
| Condition (file:line) | Inversion | Test that went red | Verdict |
|-----------------------|-----------|--------------------|---------|

## Flakes / notes
- <test>: <why it is not deterministic>
```

Capture the integration run with
`.agents/pipeline/scripts/evidence.sh <issue> test-integration -- <integration command>`
using `.commands.integration` from `.agents/sdlc.json`; the report cites the
manifest entry, not a pasted summary.

Record the gate from the script:

```sh
bash .agents/pipeline/scripts/gate.sh <issue> test pass \
  --artifact .agent/<issue>/reports/test.md
```

## Gate

`pass` only when every level ran, every AC has a passing test, every probe
went red, and the traceability script exits 0. A flaky test is a failure — fix or delete it, never
retry-until-green.
