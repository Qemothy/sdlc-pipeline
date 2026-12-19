# Skill evals

Behavioural evals for the stage skills. Each case under `cases/<name>/` has:

- `README.md` — the behaviour it guards and the expected trace;
- `prompt.txt` — the pressure prompt sent to a headless agent;
- `assert.sh` — checks the files the agent produced (exit 0 pass). It never
  trusts the agent's self-report;
- `fixtures/<name>/` — a scratch repo the case runs in.

Static validation (CI): `scripts/eval-run.sh`.
Live run (pinned model, >=2 trials): `EVAL_LIVE=1 EVAL_MODEL=provider/model scripts/eval-run.sh`.
Results append to `evals/results.jsonl`; rejected skill changes are recorded in
`.agent/evals/rejected.md`.
