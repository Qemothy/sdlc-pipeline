# Adapter contract

Skills never talk to a provider; they call
`.agents/pipeline/bin/sdlc <capability> <verb> [arguments...]`. The dispatcher
resolves the capability to `.adapters.<capability>` in `.agents/sdlc.json`
(relative to repo root or absolute), else `.agents/adapters/<capability>` in the
consumer repo. No provider code ships with the pipeline and there is no stub or
hidden fallback.

## Process rules

- Arguments pass through unchanged after `<capability>`.
- Structured commands print **one JSON value to stdout**; diagnostics go to
  stderr.
- Exit codes: `0` success; `1` valid request with a negative domain outcome
  (not found, not ready, cannot retarget); `2` usage, contract, config or
  tooling failure; `3` recognized but unsupported.
- Every adapter implements `capabilities --json`, printing
  `{"capabilities":["..."]}`. `doctor` refuses a missing required capability;
  optional capabilities have the fallbacks below.

## Capabilities

### `tickets`

Issue tracker operations.

| Verb | Arguments | Output |
| --- | --- | --- |
| `capabilities --json` | — | `{"capabilities":[...]}` |
| `view <id> --json` | ticket identifier (string or number) | Ticket JSON |
| `comment <id> --body <text>` | — | none |
| `label <id> --add <label>` / `--remove <label>` | repeatable | none |
| `claim <id>` | — | none (optional; fallback: local run lock in `.agent/<id>/`) |
| `close <id> [--comment <text>]` | — | none (optional) |
| `list [--state open\|closed\|all] [--label <label>] --json` | — | `{"tickets":[Ticket...]}` (optional) |
| `create --title <text> --body-file <path> [--label <label>] --json` | — | `{"id":"..."}` (optional) |
| `dependencies <id> --json` | — | `{"blocked_by":["..."],"blocks":["..."]}` (optional; fallback: `blocked_by` in `view`, then the batch plan) |

Provider-agnostic Ticket JSON:

```json
{
  "id": "12",
  "title": "...",
  "body": "...",
  "state": "open",
  "labels": ["ready-for-agent"],
  "assignees": [],
  "comments": [{ "author": "login", "body": "..." }],
  "blocked_by": ["10"]
}
```

`id` values are strings; `blocked_by` is optional; `state` is `open` or
`closed`. Required: `view`, `comment`, `label`.

### `codehost`

Git server / landing operations.

| Verb | Arguments | Output |
| --- | --- | --- |
| `capabilities --json` | — | `{"capabilities":[...]}` |
| `pr view <number> --json` | — | Pull request JSON |
| `pr create --head <branch> --base <branch> --title <text> --body-file <path> [--draft] --json` | — | `{"number":42,"url":"..."}` |
| `pr edit <number> [--body-file <path>] [--base <branch>]` | — | none |
| `pr ready <number>` / `pr ready <number> --undo` | — | none |
| `pr retarget <number> --base <branch>` | — | none |
| `pr close <number>` | — | none (optional) |
| `pr label <number> --add <label>` / `--remove <label>` | repeatable | none (optional; used by `flag-for-human` governance to add `needs-human-rules-review`) |

Pull request JSON:

```json
{
  "number": 42,
  "state": "open",
  "draft": true,
  "base": "main",
  "head": "sdlc/12-example",
  "mergeable": "mergeable",
  "url": "https://..."
}
```

`state` is `open`, `closed`, or `merged`; `mergeable` is `mergeable`,
`conflicting`, or `unknown`. Required: `pr.view`, `pr.create`, `pr.edit`,
`pr.ready`, `pr.retarget`. The codehost adapter never merges, enables
auto-merge, or deletes branches.

### `ci`

Continuous integration / preview workflow operations.

| Verb | Arguments | Output |
| --- | --- | --- |
| `capabilities --json` | — | `{"capabilities":[...], "triggerModel":"on-push|on-ready|manual"}` |
| `checks <pr> --json` | — | `{"checks":[{"name":"preview/deploy","state":"success","head":"<sha>","link":"..."}]}` |
| `trigger <pr>` | — | none (starts or refreshes the CI/preview run for the current head) |
| `rerun <run-id> [--failed]` | — | none (optional) |

Normalized check states: `success`, `pending`, `failure`, `skipped`,
`neutral`, `cancelled`, `error`, `unknown`. Each check **must** carry the `head`
SHA it ran on; a stale green check fails the preview wait. Empty list while no
checks exist; tooling failure exits `2`. Required: `checks`, `trigger`.

`capabilities --json` also declares `triggerModel`: `on-push` (a push starts CI;
`trigger` requests a rerun at the current head), `on-ready` (GitHub default:
`trigger` performs the draft↔ready transition), or `manual`. Logical preview
check names map to provider names with `environment.checkMap`.

### `environment`

Per-worktree dev and per-ticket preview environments.

| Verb | Arguments | Output |
| --- | --- | --- |
| `capabilities --json` | — | `{"capabilities":[...]}` |
| `init [--role dev\|preview]` | — | Initializes an isolated per-worktree slot (DB/services/ports) and writes `.runtime/env.sh` + `.env` (required when `environment.dev.mode != "none"`, or when a worktree-available preview is configured: `preview.mode` is `ephemeral`/`pool` and `preview.availableAt = "worktree"`) |
| `provision [pr] [--role dev\|preview] [--head <sha>] --json` | — | `{"url":"https://..."}` or `{"base":"https://...","hosts":{...},"actors":[...]}` |
| `url [pr] [--role dev\|preview] --json` | — | same shape as `provision`; `base` is used when present, else `url` |
| `seed [pr] [--role dev\|preview]` | — | Seeded state; exits non-zero on failure |
| `wait-healthy <url> [--timeout <seconds>]` | — | Health payload JSON; exits non-zero when unhealthy |
| `logs [pr] [--role dev\|preview]` | — | Text logs on stdout |
| `teardown [pr] [--role dev\|preview]` | — | none; exits non-zero if cleanup cannot be proven |
| `lease <pr>` | — | none (required when `environment.preview.mode=pool`) |
| `release <pr>` | — | none (required when `environment.preview.mode=pool`) |
| `gc [--dry-run]` | — | Optional garbage collector for orphaned worktree slots/stacks |
| `access <pr> [--host <name>] --json` | — | optional `{"headers":{...}}` or `{"proxy":"http://..."}` for gated previews (Access/basic auth) |

Required: `provision`, `url`, `seed`, `wait-healthy`, `logs`, `teardown`; for
`dev.mode != "none"` or a worktree-available preview (`preview.mode` in
`ephemeral`/`pool` and `preview.availableAt = "worktree"`) also `init`; for
`preview.mode = "pool"` also `lease`/`release`; when both `dev.mode = "none"`
and `preview.mode = "none"` the adapter is optional.

`url`/`provision` return `hosts` (logical host name → URL) and `actors`
(`{role, user, host?, secretRef?}`, no secrets) when the app is host-based or
has several seeded actors. `wait-healthy` prints non-sensitive identity fields:
`{"env":"preview","head":"<sha>","seedMarker":"...","providerModes":{...}}`
(`check-preview-health.sh` validates them and compares `head` with the ticket
head). The consumer's `docs/agents/preview-contract.md` (overriding the pipeline
template) defines what "seeded" and "healthy" mean. Preview data is synthetic
only.

## Optional capabilities and fallbacks

| Capability | When missing |
| --- | --- |
| `tickets.claim` | The `sdlc-agent`'s local run lock (`.agent/<id>/run.json`, `session-id`) is authoritative; never run two agents on one ticket. |
| `tickets.dependencies` / `blocked_by` | The `batch-dependency-resolver` agent's graph is authoritative; the ticket body's `Blocked by:` declaration is recorded by the resolver. |
| `tickets.comment` / `tickets.label` | Required — a tracker without them cannot run the pipeline. |
| `codehost.pr.retarget` | Required for stacked batches; a consumer that refuses it cannot stack children. |
| `codehost.pr.label` | `flag-for-human` governance prints the label to apply manually when the adapter lacks `pr.label`. |
| `environment.access` | Smoke/browser agents navigate the preview directly when no gated access helper is supplied. |
| `ci.rerun` | Infrastructure retries are done manually in the provider UI and recorded as evidence; the gate still applies. |

## Check plugins

Deterministic checks follow `contracts/checks.md`; `sdlc check run` executes
core, pack and `.agents/checks/*` executables.

## Dispatcher guarantees

- Missing/non-executable adapter or unknown capability → stderr message, exit `2`.
- `sdlc doctor` checks required capabilities/verbs, model diversity, manifest
  shape, doc defaults and agent rendering drift.
- `sdlc adapter test` checks each configured adapter's capability declaration.
