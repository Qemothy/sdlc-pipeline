---
name: sdlc-security
description: Use when the diff touches a route, tenant-owned data, PII, secrets, uploads or webhooks.
disable-model-invocation: true
---

# Security

Deep stage. Scope is the diff: skip nothing it touches, audit nothing outside.
Skip (`skip --reason "no routes, auth, PII, secrets, uploads, or webhooks"`)
when the diff touches none of those surfaces (the default security audit is
blocking but non-mandatory, so this skip requires a reason). Do **not** run the
unit/integration test suite here (`sdlc-test` runs before audits); execute only
targeted requests or probes for the authz matrix and touched security surfaces.

## 1. Authz matrix

For every added or changed route, execute:

| Route | anonymous | <role A> | <role B> | owner | other boundary |
|-------|-----------|----------|----------|-------|----------------|

Roles come from `.domain.roles` (capability bundles, never ranked); the
isolation column uses `.domain.isolation` and is skipped when `none`. Expected
cells from the spec and ADRs. A cell is verified by a request, not by reading
code. A 200 where a denial is expected is **critical**.

## 2. Tenancy and RLS

- Every query behind the isolation boundary is scoped server-side; the
  boundary id never comes from the client.
- Cross-boundary read and write with a second boundary's real ids, then the same
  in a DB session with **no** boundary context when the data layer supports it:
  every configured layer must reject.
- A new isolated table has its boundary column and policy; a missing policy
  fails the gate.

## 3. Data exposure

- No PII in logs, errors, analytics, URLs or client bundles.
- No secrets in the client bundle or repo; test keys only outside prod.
- Previews: synthetic data, providers in sink/test/mock modes.
- Vulnerability and exploit detail stays in `.agent/<issue>/reports/` only.

## 4. Surface-specific

Only what the diff introduces: uploads, webhooks, auth flows, spec-named rate
limits, CSRF and session-cookie flags, headers and CORS. State the protection
and prove it with a request or test; no wildcard origin with credentials.

## Write

`.agent/<issue>/reports/security.md`:

```markdown
**Status:** pass | fail | blocked

| # | Finding | Severity | Evidence (command) | Fix |
|---|---------|----------|--------------------|-----|

## Authz matrix
| Route | ... |
## Accepted risks
- <risk>: <spec/ADR that permits it>
```

## Gate

```sh
bash .agents/pipeline/scripts/gate.sh <issue> security pass \
  --artifact .agent/<issue>/reports/security.md
```

`pass` requires every matrix cell executed and zero unresolved high/critical
findings; medium/low only under Accepted risks with the permitting spec or ADR.
