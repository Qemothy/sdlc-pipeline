# CI triggers, retries and escalation (single owner)

Single owner for when CI and previews run, how a red is classified, and when
the implementer escalates. Skills point here.

## Trigger

`triggerModel` (`on-push | on-ready | manual`, per `contracts/adapters.md`) is
declared by the ci adapter. On `on-ready` (GitHub default) a draft push triggers
nothing; `codehost pr ready` starts CI. On `on-push` a push starts CI.
After pushing a fix (or opening a draft needing checks), request a fresh run at
the current head:

```sh
bash .agents/pipeline/scripts/retrigger-ci.sh <pr>
```

`handoff.sh` alone writes `run.json.status = ready` and marks the PR ready;
`retrigger-ci.sh` may mark it ready only to obtain checks. Never assume a push
reruns CI or the preview.

## Classify a red before calling it a blocked gate

- **test-only defect** — flaky wait, timeout, fixture or navigation ordering:
  fix the test, re-run the affected tier, record it with `evidence.sh`, push,
  and call `retrigger-ci.sh` if CI needs it. Never spends review budget.
- **infrastructure flake** — runner-wide timeouts, DNS, cold worker, or a
  cold-start 503 on the fresh preview's first load that clears on retry while
  the health endpoint is green: `.agents/pipeline/bin/sdlc ci rerun <run-id>
  --failed` (or provider UI when `rerun` is undeclared); record run id and
  retry as evidence. No commit, no draft↔ready toggle, no fix budget. **Bound:**
  one re-run per cause — a repeat is a real failure.
- **`main` moved under the branch** — rebase and carry it per
  `contracts/deltas.md`.
- **product or spec conflict** — stop for a human: name the disagreeing clause
  and ADR.
- **failed build or seed** — a product failure; quote the first actionable job
  log line and stop.

Anything else, or a red repeating after its bound: debug with `sdlc-debug`, no
blind retry.

## Escalation and bounds

- **Test-only fixes** — never a reason to record `blocked`.
- **Infrastructure** — one re-run per cause.
- **Audit + review rounds** — determined once at `sdlc-plan` from ticket
  complexity via `.gates.complexityRounds` (`simple=1`, `medium=2`, `complex=3`;
  fallback `.gates.reviewRounds`). Round 1 is `full`; rounds `2..N` are
  automatic `fix-verify`. After round `N`, apply final-round fixes, pass
  `check` + `test`, and proceed without opening round `N+1`.
- **Three failed fixes** — stop the repeating agent. Record in `implement.md`
  the debug bundle (tight repro, what was ruled out, last good / first bad
  states, surviving hypothesis), then hand the ticket to a fresh session on the
  stronger implementer model. Never open round four on the same reasoning.
