# CI triggers, retries and escalation (single owner)

This file is the one place the rules live for when CI and previews run, how a
red is classified, and when the implementer escalates. Skills point here
instead of restating it.

## Trigger

The ci adapter declares its `triggerModel` (`on-push | on-ready | manual`) in
`ci capabilities --json`. On a provider using `on-ready` (GitHub
`pull_request: ready_for_review`), opening a draft PR and pushing commits
trigger nothing; `codehost pr ready` is the event that starts CI and the
preview. On `on-push` providers a push starts CI/preview; the adapter's
`trigger` requests a fresh run at the current head. Checks must report the
`head` SHA they ran on; a green check for another head is stale and fails the
preview wait.

After pushing a fix (or opening a draft that still needs checks), request a
fresh run at the current head with:

```sh
bash .agents/pipeline/scripts/retrigger-ci.sh <pr>
```

`handoff.sh` is the only writer of `run.json.status = ready`, and
`codehost pr ready` belongs to it. Never mark the PR ready yourself except
through `retrigger-ci.sh` (to obtain checks) and `handoff.sh` (to certify the
run). Never assume a push reruns CI or the preview.

## Classify a red before calling it a blocked gate

- **test-only defect** — a flaky wait, timeout, fixture, or navigation
  ordering: fix the test, re-run only the affected tier, record it with
  `evidence.sh`, push, and call `retrigger-ci.sh` when a CI or preview run is
  needed. This never spends the review budget (`contracts/deltas.md`).
- **infrastructure flake** — runner-wide timeouts, DNS, a cold worker, or a
  cold-start 503 on the freshly deployed preview's first page load that clears
  on a direct retry while the health endpoint named by the preview contract is
  green: re-run the failed workflow once with
  `.agents/pipeline/bin/sdlc ci rerun <run-id> --failed` (when the adapter
  declares `rerun`; otherwise in the provider UI) and record the run id and
  retry as evidence. No commit and no draft↔ready toggle; it does not spend the
  fix budget either. **Bound:** one re-run per cause — if it repeats, debug it
  as a real failure.
- **`main` moved under the branch** — rebase and carry the certified round with
  `review-round.sh rebase <issue> <head> --reason <text>`; a clean rebase is
  not a new source delta (`contracts/deltas.md`).
- **product or spec conflict** — stop for a human: name the clause and the ADR
  that disagree.
- **failed build or failed seed** — not infrastructure; read the job log, quote
  the first actionable line, and stop.

A red that is none of these, or that repeats after its bound is spent, is a
real failure: debug it with `sdlc-debug`, do not retry it blind.

## Escalation and bounds

- **Test-only fixes** — keep fixing the test until it is green. Each deliberate
  re-trigger is a fresh attempt; a test-caused red is never a reason to record
  `blocked`.
- **Infrastructure** — one re-run per cause (above).
- **Review rounds** — `.gates.reviewRounds` (default 5) is the round budget;
  `review-round.sh` enforces the round-3 fix-verify and convergent-extension
  rules. Past the budget the head is blocked and a human decides next.
- **Three failed fixes** — after three failed fixes to the same failure (or
  three failed fix rounds), stop the same agent repeating its reasoning.
  Record the debug bundle (tight repro command, what was ruled out and how, the
  last known-good and first known-bad states, the surviving hypothesis) and the
  escalation in `implement.md`, then hand the ticket to a fresh session on the
  stronger implementer model; do not open round four on the same reasoning.
  When the round budget is spent, the run is blocked and a human decides next.
