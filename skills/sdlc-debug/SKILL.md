---
name: sdlc-debug
description: Use when a gate or preview failure is not understood, before any speculative fix.
disable-model-invocation: true
---

# Debug

For a failure you do not understand, not as a substitute for reading the error.

1. **Reproduce.** Build the tightest loop that goes red before any edit (one
   test, request or browser step); minimise it until every part is load-bearing.
   It becomes the regression test.
2. **Narrow.** One variable at a time. For preview-only failures compare data,
   isolation policies, seeded actors and provider modes (`preview.md`); a
   first-request 503 follows `contracts/ci-retries.md`.
3. **Fix the cause** with that regression test; re-run an intermittent fix
   twice. If no seam is deep enough to reproduce it, report that as an
   architectural finding instead of writing a false-confidence test. Never
   silence the check that caught it.
4. Tag temporary logs with a unique `[DEBUG-a4f2]` prefix; before declaring
   done grep `[DEBUG-`, re-run the original repro, and delete throwaway
   prototypes.

Three failed fixes (or each fix surfacing a new problem elsewhere): stop and
escalate per `contracts/ci-retries.md`.
