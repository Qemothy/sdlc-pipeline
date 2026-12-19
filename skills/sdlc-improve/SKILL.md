---
name: sdlc-improve
description: Use after a ticket finishes, blocks, or is refined; turn the run's evidence into checks, gotchas and skill proposals instead of more prose.
disable-model-invocation: true
---

# Improve

The pipeline improves itself only by turning repeated mistakes into
deterministic checks. More prose is the last resort.

## Gather facts

```sh
bash .agents/pipeline/scripts/reflect.sh <issue>
bash .agents/pipeline/scripts/cost-report.sh <issue>
```

This writes `.agent/<issue>/lessons.md` with the non-pass gates, retries,
review rounds and evidence counts, and prints per-stage evidence failures and
optional token use. Add transcript stumbles with `path:line` references; never
invent one.

## Two-strike rule

A mistake seen once is a note. A mistake seen **twice** becomes a check, fixed
at the highest level that works, in this order:

1. **Architecture** — make the wrong shape impossible (types, seams, one owner).
2. **Types** — a type that rejects the mistake.
3. **Lint / scan** — a rule whose message names the fix
   (`scripts/quality-scan.sh`, `scripts/ui-values.sh`, a project linter).
4. **Test** — a permanent test that fails on the past mistake.
5. **Docs last** — a gotcha in `docs/agents/gotchas.md`, never a new paragraph
   in a skill.

Every new check must be proven to fail on a real past mistake, and any
exception carries an expiry date (the `gotchas.sh check` max-age rule).

## Write down what happened

```sh
bash .agents/pipeline/scripts/gotchas.sh add "<what happened>" "<why>" \
  "<what to do instead>" "<file>" [--check <enforcer path>]
```

Rulings (`implement.md`) that outlive the ticket are copied into the PR body
(`verify-handoff.sh` enforces it) and, when they are preferences, into the
consumer's `docs/agents/gotchas.md` or an ADR.

## Skill edits are proposals

Do not edit `.agents/pipeline/skills/**` or `.agents/pipeline/scripts/**` in a
ticket run; the floor scan flags agent-config changes. Write the proposed edit
and the pressure case that proves the old wording failed (an agent run without
the skill/with the old wording, its excuse quoted verbatim) to
`.agent/<issue>/lessons.md`. A human applies it and runs
`scripts/eval-run.sh`.

## Weekly housekeeping

`bash .agents/pipeline/scripts/housekeeping.sh` is read-only and reports:

- every suppression still in the repo, to re-check whether it is needed;
- outdated dependencies, merged branches still present, stale gotchas.

With `--file-issues` it files one deduplicated issue (max 10 per run) when the
tracker adapter has `create`.

## Skill quality loop

- Skills are tested first: before changing a skill, run a subagent without it
  and record its excuse, then close that loophole.
- Discipline rules use "never/always"; output-shape problems use a positive
  recipe (the four states above are a recipe, not a prohibition).
- Measure with `scripts/eval-run.sh` (static in CI; `EVAL_LIVE=1` against a
  pinned model, ≥2 trials, negative control, adherence read from the files the
  agent opened, not its self-report). Keep rejected skill changes and gap
  intakes from blocked runs in `.agent/evals/`.
