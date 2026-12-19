---
name: sdlc-pr
description: Use when every gate is green and the work is ready to become a ready-to-merge PR.
disable-model-invocation: true
---

# PR

> Stage addendum: if `docs/agents/stages/pr.md` exists, read it before acting; it owns repo-specific rules for this stage.

The run ends here. You open the PR; the human merges.

## Before opening

If `governance.ruleEdits` is `flag-for-human`, a diff touching protected files
or agent-owned config must carry the `governance.rulesLabel` (default
`needs-human-rules-review`); `handoff.sh` adds it through `codehost pr.label`
when available and prints it otherwise. Never remove that label yourself.

- Rebase on the ticket's base: `origin/<baseBranch>` for a root, the parent's
  head for a stacked ticket (never the default branch while the parent is
  unmerged). Resolve conflicts by intent; never `--abort` or drop a change.
  Carry a clean rebase per `contracts/deltas.md`.
- Tree clean, branch equals `run.json.branch`, commits atomic and referencing
  the ticket. Every stage through `pr` is in `gates.json` as `pass` (with
  artifact) or `skip` (with reason).
- Definition of done, on top of the ACs (say why for any that does not apply):
  no `[DEBUG-` left in the tree; no dead, commented-out or orphaned code; docs
  and ADRs match any changed public contract; nothing outside the ticket
  (unrelated cleanup becomes a follow-up issue); a risky change names its
  rollback under Merge Danger.
- Run `bash .agents/pipeline/scripts/reflect.sh <issue>` and fill
  `lessons.md`: enforceable lessons become check backlog items, gotchas go in
  via `scripts/gotchas.sh add`, prose skill edits wait for a human.

## Body

Fill every section of the PR template (`docs.prTemplate`, else
`.github/pull_request_template.md`, else
`.agents/pipeline/templates/pull_request_template.md`) into
`.agent/<issue>/pr-body.md`, no placeholders left. Evidence comes from this
session; a perf number without a tool artifact is "not measured". Copy every
`Ruling:` from `implement.md` verbatim and the disagreements from
`reports/review.md`. "None" under Not verified is a claim. No vulnerability
detail or secret (`contracts/untrusted-content.md`).

## Open

```sh
jq --arg head "$(git rev-parse HEAD)" --arg branch "$(git branch --show-current)" \
  '.head = $head | .branch = $branch' .agent/<issue>/run.json > /tmp/run.json &&
  mv /tmp/run.json .agent/<issue>/run.json
git push -u origin HEAD
base="$(.agents/pipeline/bin/sdlc config get .baseBranch main)"
[ -f .agent/<issue>/predecessor.json ] && base="$(jq -r '.branch' .agent/<issue>/predecessor.json)"
.agents/pipeline/bin/sdlc codehost pr create \
  --head "$(git branch --show-current)" --base "$base" \
  --title "$(git log -1 --pretty=%s)" --body-file .agent/<issue>/pr-body.md --draft --json
bash .agents/pipeline/scripts/gate.sh <issue> pr pass --artifact .agent/<issue>/pr-body.md
```

If the draft already exists (opened for `sdlc-preview`), push and run
`sdlc codehost pr edit <number> --body-file .agent/<issue>/pr-body.md` instead
of `pr create`.

## Handoff

```sh
jq --argjson pr <number> '.pr = $pr' .agent/<issue>/run.json > /tmp/run.json &&
  mv /tmp/run.json .agent/<issue>/run.json
bash .agents/pipeline/scripts/handoff.sh <issue>
```

`handoff.sh` runs `verify-handoff.sh`; on failure it records `blocked` and
leaves the PR draft, on success it records `ready` and marks the PR ready.
There is no override: never hand-edit `run.json.status`. Never merge, enable
auto-merge, or delete the branch or worktree; never rewrite evidence.

## Gate

`pass` only when `verify-handoff.sh` passes at the recorded head and the body
has every template section filled.
