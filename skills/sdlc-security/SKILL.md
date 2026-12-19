---
name: sdlc-security
description: Use when the diff touches a route, tenant-owned data, PII, secrets, uploads or webhooks.
disable-model-invocation: true
---

# Security

Deep stage. Scope is the diff: skip nothing it touches, audit nothing outside it.

## 1. Authz matrix

For every added or changed route, execute:

| Route | anonymous | <role A> | <role B> | owner | other tenant |
|-------|-----------|----------|----------|-------|--------------|

Roles come from the spec and `docs/agents/domain.md` (capability bundles, never
ranked); expected cells from the spec and ADRs. A cell is verified by a request,
not by reading code. A 200 where a denial is expected is **critical**.

## 2. Tenancy and RLS

- Every tenant-owned query is scoped server-side; the tenant never comes from
  the client.
- Attempt cross-tenant read and write with a second tenant's real ids, then the
  same in a DB session with **no** tenant context: both layers must reject.
- A new tenant-owned table has a tenant column and a policy; a missing policy
  fails the gate.

## 3. Data exposure

- No PII (government ids, names, payment, health) in logs, errors, analytics,
  URLs or client bundles.
- No secrets in the client bundle or repo; test keys only outside prod
  (`security-scan.sh` runs in `sdlc-check` and again at handoff).
- Previews: synthetic data, providers in sink/test/mock modes.
- Keep vulnerability and exploit detail in `.agent/<issue>/reports/` only.

## 4. Surface-specific

Only what the diff introduces: uploads (type/size/traversal/signed-URL reuse),
webhooks (signature, replay, idempotency), auth flows (token lifetime, session
fixation), spec-named rate limits; state-changing cookie routes need CSRF
protection (SameSite + origin check), shown with a cross-origin request;
session cookies are `HttpOnly`, `Secure`, `SameSite`, asserted in a test. A
header or CORS change lists each header and allowed origin; no wildcard origin
with credentials.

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
