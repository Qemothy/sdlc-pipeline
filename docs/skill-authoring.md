# Skill authoring and self-improvement

## Write skills test-first

Before writing or changing a skill, run a subagent **without** it (or with the
old wording) on the task, record its excuse verbatim, then write the smallest
instruction that closes that loophole. Keep the scenario as a pressure case in
`evals/cases/`.

- Discipline rules ("never merge", "never silence a check") are phrased as
  prohibitions.
- Output-shape problems (missing states, weak tests, bloated components) are
  phrased as a positive recipe — a "don't" tends to make them worse.
- Size limits: `SKILL.md` ≤ 20 KB; details live in referenced files. A rule
  with a deterministic enforcer is one line plus a pointer, not a paragraph.

## Measure, do not trust

`evals/run.sh` (static) validates cases and lints skills in CI.
`EVAL_LIVE=1 EVAL_MODEL=<pinned model> EVAL_TRIALS=2 scripts/eval-run.sh` runs
each case in a scratch repo, asserts on the files the agent actually produced
(not its self-report), and appends to `evals/results.jsonl`. Keep a negative
control (no skill / old wording), at least two trials per cell, and a ledger of
rejected changes.

## Turn lessons into checks

`scripts/reflect.sh <issue>` gathers facts (non-pass gates, rounds, evidence)
into `.agent/<issue>/lessons.md`. The two-strike rule: a mistake seen twice
becomes a check, fixed at the highest level that works — architecture → types
→ lint/scan → test → docs last. Every check is proven to fail on the real past
mistake. Exceptions carry an expiry date.

## Gotchas

`docs/agents/gotchas.md` (consumer repo) holds what happened, why, what to do
instead, file, and the check that now prevents it. `scripts/gotchas.sh add`
records one; `gotchas.sh check` fails on missing files/enforcers or entries
older than 90 days with no check.

## Housekeeping

`scripts/housekeeping.sh` is read-only: suppression inventory, dependency
report, merged branches, stale gotchas. `--file-issues` files at most one
deduplicated issue per run when the tracker adapter supports `create`.

## Model escalation

After three failed fix rounds on one ticket, a fresh implementer session on the
stronger model takes over (record in `implement.md`) instead of repeating round
four with the same reasoning. Record optional token use per stage in
`.agent/<issue>/evidence/tokens.jsonl` (`{"stage":"...","tokens":123}`) and
summarize with `scripts/cost-report.sh <issue>`.
