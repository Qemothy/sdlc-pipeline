# Adapter contract

The pipeline never talks to a provider directly. Skills call stable verbs
through the `sdlc` dispatcher:

```sh
.agents/pipeline/bin/sdlc <capability> <verb> [arguments...]
```

The dispatcher resolves `<capability>` to a concrete, consumer-owned
executable:

1. `.adapters.<capability>` in `.agents/sdlc.json`, when present (a path
   relative to the repository root, or an absolute path).
2. Otherwise `.agents/adapters/<capability>` in the consumer repository.

The pipeline repository ships **no concrete provider implementation**. Every
consumer supplies its own executables — any language, any provider. The
dispatcher never falls back to a stub or a hidden default.

## Process rules

- Arguments are passed through unchanged after `<capability>`.
- Structured commands print **one JSON value to stdout** and nothing else.
  Diagnostics belong on stderr.
- Exit codes:
  - `0` — success.
  - `1` — a valid request with a negative domain outcome (not found, cannot
    retarget, not ready yet).
  - `2` — usage, contract, configuration, or tooling failure.
  - `3` — the operation is recognized but unsupported by this adapter.
- Every adapter implements:

```sh
sdlc <capability> capabilities --json
```

  printing `{"capabilities":["..."]}`. Capabilities are the verb or feature
  names this adapter implements. The dispatcher's `doctor` refuses a missing
  required capability; optional capabilities have documented fallbacks.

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

`id` values are strings in the contract; adapters may serialize numeric ids as
strings (`"12"`). `blocked_by` is optional. `state` is `open` or `closed`.

Required capabilities: `view`, `comment`, `label`.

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

`state` is `open`, `closed`, or `merged`. `mergeable` is `mergeable`,
`conflicting`, or `unknown`.

Required capabilities: `pr.view`, `pr.create`, `pr.edit`, `pr.ready`,
`pr.retarget`.

The pipeline only ever asks a human to merge; `codehost` never merges, enables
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
`neutral`, `cancelled`, `error`, `unknown`. Each check **must** carry the
`head` SHA it ran on; `wait-for-preview.sh` rejects a green check whose head
does not match the ticket head. An adapter returns an empty list while no
checks exist yet; a tooling failure exits `2`.

Required capabilities: `checks`, `trigger`.

The adapter declares `triggerModel` in `capabilities --json`:
`on-push` (a push starts CI; `trigger` requests a rerun at the current head),
`on-ready` (GitHub default: `trigger` performs the draft↔ready transition that
produces `ready_for_review`), or `manual` (documented manual path). The
pipeline never assumes a trigger model; `retrigger-ci.sh` validates the
declared value and delegates to `trigger`. Logical preview check names in the
manifest can be mapped to provider names with `environment.checkMap`.

### `environment`

Per-ticket ephemeral preview environments.

| Verb | Arguments | Output |
| --- | --- | --- |
| `capabilities --json` | — | `{"capabilities":[...]}` |
| `provision <pr> [--head <sha>] --json` | — | `{"url":"https://..."}` or `{"base":"https://...","hosts":{...},"actors":[...]}` |
| `url <pr> --json` | — | same shape as `provision`; `base` is used when present, else `url` |
| `seed <pr>` | — | Seeded state; exits non-zero on failure |
| `wait-healthy <url> [--timeout <seconds>]` | — | Health payload JSON; exits non-zero when unhealthy |
| `logs <pr>` | — | Text logs on stdout |
| `teardown <pr>` | — | none; exits non-zero if cleanup cannot be proven |
| `lease <pr>` | — | none (required when `environment.tier=leased`) |
| `release <pr>` | — | none (required when `environment.tier=leased`) |
| `access <pr> [--host <name>] --json` | — | optional `{"headers":{...}}` or `{"proxy":"http://..."}` for gated previews (Access/basic auth) |

Required capabilities: `provision`, `url`, `seed`, `wait-healthy`, `logs`,
`teardown`. For `environment.tier=leased`, `lease` and `release` are also
required. For `environment.tier=none` the environment adapter is optional.

`url` / `provision` return actor and host information when the application is
host-based or has several seeded actors: `hosts` maps a logical host/tenant
name to its URL and `actors` lists `{role, user, host?, secretRef?}` without
embedding secrets. `wait-healthy` must print non-sensitive identity fields:
`{"env":"preview","head":"<sha>","seedMarker":"...","providerModes":{...}}`;
`scripts/check-preview-health.sh` validates those fields and compares `head`
with the ticket head. `lease`/`release` prevent two runs colliding on a shared
(leased) environment; `finish-ticket.sh` releases leases best-effort and aborts
release/teardown through the adapter.

The preview contract in the consumer's `docs/agents/preview-contract.md`
(overriding `.agents/pipeline/templates/docs/agents/preview-contract.md`)
defines what "seeded" and "healthy" mean for that project. Preview data is
synthetic only; the pipeline never promotes a preview to production.

## Optional capabilities and fallbacks

| Capability | When missing |
| --- | --- |
| `tickets.claim` | The orchestrator's local run lock (`.agent/<id>/pid`, `run.json`) is authoritative; never run two agents on one ticket. |
| `tickets.dependencies` / `blocked_by` | The planner agent's graph is authoritative; the ticket body's `Blocked by:` declaration is recorded by the planner. |
| `tickets.comment` / `tickets.label` | Required — a tracker without them cannot run the pipeline. |
| `codehost.pr.retarget` | Required for stacked batches; a consumer that refuses it cannot stack children. |
| `codehost.pr.label` | `flag-for-human` governance prints the label to apply manually when the adapter lacks `pr.label`. |
| `environment.access` | Smoke/browser agents navigate the preview directly when no gated access helper is supplied. |
| `ci.rerun` | Infrastructure retries are done manually in the provider UI and recorded as evidence; the gate still applies. |

## Check plugins

Deterministic checks (floor scan, secret scan, UI tokens, dependency guard and
any consumer-owned check) follow `contracts/checks.md`:
`<check> --base <sha> --head <sha>` prints findings JSON and exits 0/1/2.
`sdlc check run` executes core, pack and `.agents/checks/*` executables.

## Dispatcher guarantees

- Missing or non-executable adapter → clear stderr message, exit `2`.
- Unknown capability → exit `2`.
- `sdlc doctor` checks every required capability, every required verb, model
  diversity, manifest shape, doc defaults, and agent rendering drift.
- `sdlc adapter test` checks the capability declaration of every configured
  adapter.
