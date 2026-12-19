---
name: sdlc-pr
description: Use when every gate is green and the work is ready to become a ready-to-merge PR.
disable-model-invocation: true
---

# PR

The run ends here. You open the PR; the human merges.

## Before opening

- Rebase on the ticket's base: `origin/<baseBranch>` (from `.agents/sdlc.json`,
  default `origin/main`) for a root, the parent's head for a stacked ticket.
  Never rebase a stacked branch onto the default branch while its parent is
  unmerged. Resolve conflicts by intent (both sides' primary source), never
  `--abort`, never drop a change silently. Write the tracker's closing
  reference under `## Summary` (pattern in `.agents/sdlc.json`
  `.tickets.closingPattern`, default `Closes #<issue>`): `verify-handoff.sh`
  refuses a body without it, and the tracker closes the ticket from that line.
- Tree clean; every stage through `pr` is present in `gates.json` and `pass` (or
  `skip` with a written reason), every `pass` naming its artifact. Gates are
  stamped by `.agents/pipeline/scripts/gate.sh`, never typed.
- Branch matches `run.json.branch` (the worktree's branch or
  `sdlc/<issue>-<slug>`); commits atomic, each referencing the ticket.
- Record the handoff head and branch in `run.json`:

  ```sh
  jq --arg head "$(git rev-parse HEAD)" --arg branch "$(git branch --show-current)" \
    '.head = $head | .branch = $branch' .agent/<issue>/run.json > /tmp/run.json &&
    mv /tmp/run.json .agent/<issue>/run.json
  ```

## Definition of done

A standing bar for every ticket, on top of its acceptance criteria. Check each
item before opening; for any that does not apply, say so and why.

- No debug output left: grep the source tree for `[DEBUG-` and confirm nothing
  remains.
- No dead code, commented-out blocks, or exports the diff orphaned. A replaced
  path is deleted or merged unless a documented external consumer keeps it.
- When UI, a data path, or in-app navigation changed: the deterministic
  interaction guard is green in CI or a required preview check, and the PR
  carries the project budget comparison / measurement artifact (or names the
  missing-budget gap).
- Docs describe the current state. Any changed public contract or decision has
  its doc or ADR updated, and the PR names it.
- Changes stay inside the ticket. An unrelated cleanup becomes a follow-up issue,
  not a drive-by edit.
- A risky change names its rollback path under **Merge Danger**.
- Self-improvement: run `bash .agents/pipeline/scripts/reflect.sh <issue>` and
  fill `.agent/<issue>/lessons.md`. Each enforceable lesson becomes a check
  backlog item (architecture > type > lint > test > docs last); gotchas go into
  `docs/agents/gotchas.md` with `scripts/gotchas.sh add`. Prose skill edits wait
  for human approval.
- Every `Ruling:` from `implement.md` appears verbatim in the PR body
  (`verify-handoff.sh` refuses otherwise).
- Performance and headers: `.agent/<issue>/evidence/perf-sample.json` is
  validated by `check-perf-sample.sh` when UI/data/navigation changed, and the
  preview header check output is quoted.
- Never include vulnerability details, exploit steps or secrets in the PR body,
  commits or ticket comments (`contracts/untrusted-content.md`).

## Body

Fill the project PR template (`docs.prTemplate` in `.agents/sdlc.json`, else
`.github/pull_request_template.md` or the pipeline default
`.agents/pipeline/templates/pull_request_template.md`) into
`.agent/<issue>/pr-body.md` — every section, no placeholders left:

- **Summary** — the smallest diagram/tree that explains the change.
- **Stack** — `Depends on: #<n>` (`<branch>`), `Merge after: #<n>`, and
  `Merge with: a merge commit`; `None` for a root. The PR base is the parent
  branch, not `main`.
- **Evidence** — before/after, test output summary, the exact commands run. The
  output must come from this session; a previous green run or an agent's success
  report is not evidence. Every perf number cites a tool artifact; without one
  it is "not measured".
- **Rulings** — every `Ruling:` from `implement.md`, with what it costs if
  wrong. A ruling that dies with the workspace was a decision made in secret.
- **Verify on preview** — URL, seeded tenant/actor, exact path, expected result,
  screenshot paths (`.agent/<issue>/evidence/*.png` on this machine).
- **Not verified** — anything the gates did not cover. Never leave this blank
  when something was skipped; "none" is a claim.
- **Merge Danger** — one-way or two-way door, blast radius, ramifications.
- **Review disagreements** — copy from `reports/review.md`; empty only if none.

## Open

```sh
git push -u origin HEAD
base="$(.agents/pipeline/bin/sdlc config get .baseBranch main)"
if [ -f .agent/<issue>/predecessor.json ]; then
  base="$(jq -r '.branch' .agent/<issue>/predecessor.json)"
fi
.agents/pipeline/bin/sdlc codehost pr create \
  --head "$(git branch --show-current)" --base "$base" \
  --title "$(git log -1 --pretty=%s)" --body-file .agent/<issue>/pr-body.md --draft --json
bash .agents/pipeline/scripts/gate.sh <issue> pr pass --artifact .agent/<issue>/pr-body.md
```

## Handoff

Record the PR number, then hand off through the one script that can mark the run
ready:

```sh
jq --argjson pr <number> '.pr = $pr' .agent/<issue>/run.json > /tmp/run.json &&
  mv /tmp/run.json .agent/<issue>/run.json
bash .agents/pipeline/scripts/handoff.sh <issue>
```

`handoff.sh` runs `verify-handoff.sh` (missing stage, unbacked pass, stale gate,
missing `implement.md`, mismatched branch/head, clock disagreement, or a review
report that names another head). On any failure it records `status: blocked` and
leaves the PR draft; on success it records `status: ready` and calls
`.agents/pipeline/bin/sdlc codehost pr ready <pr>`. `--check` verifies and
records the status without touching the PR.

On providers triggered by review readiness (GitHub `ready_for_review`), opening
a draft PR and pushing commits trigger nothing; `codehost pr ready` is the
event that starts CI and the preview. If CI or the preview
fails, or a fix is pushed after the PR is ready: run the full local gate, push,
then `bash .agents/pipeline/scripts/retrigger-ci.sh <pr>` (requests a fresh run),
wait for the fresh checks, and re-run the affected stages before calling the
run green. Never assume a push reruns CI or the preview.

A blocked gate is a hard stop. Never hand-edit `run.json.status`, never write a
"human override" note, and never mark the PR ready yourself except through
`retrigger-ci.sh` (to obtain checks) and `handoff.sh` (to certify the run). The
human owns the merge; a blocked run is handed back as a draft.

The human merges a stack bottom-up, parents before children, with a merge
commit. A child merges only once its base is the default branch: the
orchestrator retargets it through `sdlc codehost pr retarget <n> --base <baseBranch>`
when its parent merges (manual fallback: same adapter verb). Merging a child
into a branch that already merged lands the work nowhere: the ticket stays
open, and `.agent/<n>/run.json` claims a merge the default branch does not
contain.

## Never

- Never merge, never enable auto-merge, never delete the branch or worktree.
- Never rewrite evidence to look greener than it is.

## Gate

`pass` only when the tree is clean, `verify-handoff.sh` passes at the recorded
head, the PR body has every section (closing reference, rulings, evidence,
performance/header evidence, Not verified, Merge Danger), and the lessons
scaffold exists.
