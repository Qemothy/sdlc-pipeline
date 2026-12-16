# Issue tracker contract

Work items live in the project's tracker. The pipeline never calls a tracker CLI
directly: every read and write goes through the `tickets` adapter behind the
dispatcher.

## Canonical source

- **The tracker is the single source of truth for work items**: ticket scope,
  acceptance criteria, dependencies, status, comments, and claims.
- **The repository docs are the single source of truth for behaviour and
  decisions**: specs, ADRs, glossary, and the manifest. A ticket points at a
  spec section; it never restates it.
- **Never mirror ticket bodies into the repo.** `.agent/<id>/` is run evidence,
  not a ticket copy: plans, reports, traces, and gate results. It is gitignored
  and never the source of scope.
- If a doc and a ticket disagree about scope or status, the ticket wins; if they
  disagree about behaviour, the spec wins and the ticket is wrong.

## Operations

Use the dispatcher, never a provider CLI:

```sh
.agents/pipeline/bin/sdlc tickets view <id> --json
.agents/pipeline/bin/sdlc tickets comment <id> --body "..."
.agents/pipeline/bin/sdlc tickets label <id> --add <label>
.agents/pipeline/bin/sdlc tickets claim <id>
.agents/pipeline/bin/sdlc tickets close <id> --comment "..."
```

The adapter contract (`contracts/adapters.md`) defines the normalized ticket
JSON: id, title, body, state, labels, assignees, comments, and declared
blockers. A consumer whose adapter lacks `claim` or `dependencies` falls back to
the local run lock and the planner's batch graph.

## Conventions

- **Ticket shape**: every implementation ticket follows
  `docs/agents/ticket-template.md` (numbered ACs, spec pointer, preview
  scenario, Definition of Ready). `sdlc-intake` rejects anything else.
- **Labels**: the canonical roles live in `docs/agents/triage-labels.md`; the
  ready and needs-info labels are configured in `.agents/sdlc.json` `.tickets`.
- **Dependencies**: the planner's `.agent/batch-plan.json` is authoritative for
  a batch. Native tracker dependency links or a `Blocked by:` declaration are
  inputs the planner may read, not a gate the pipeline re-implements.
- **Claim**: `tickets claim <id>` when supported; otherwise the local
  `.agent/<id>/pid` + `run.json` lock is the claim.
- **Closing**: the merged pull/merge request carries the tracker's closing
  reference (configured in `.tickets.closingPattern`); the pipeline never closes
  a ticket by hand.
