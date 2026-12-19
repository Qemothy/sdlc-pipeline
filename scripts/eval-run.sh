#!/usr/bin/env bash
# Behavioural eval runner for the pipeline's stage skills.
#
# Static mode (default): validates every eval case (README, prompt.txt,
# assert.sh is executable) and runs lint-skills. Always safe in CI.
# Live mode (EVAL_LIVE=1): for each case, copies fixtures/<case>/ to a scratch
# repo, runs `opencode run` headless with the case prompt and the pinned
# model, then runs assert.sh in that repo. Results append to
# evals/results.jsonl with the opencode version, model id, trial number and
# pass/fail — self-report is never the signal, the asserted files are.
#
# Env: EVAL_LIVE=1  EVAL_MODEL=<provider/model>  EVAL_TRIALS=2  EVAL_FILTER=<case>
#
# Usage: eval-run.sh [evals-dir]
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
evals="${1:-$root/evals}"
[ -d "$evals/cases" ] || { echo "evals: no cases directory at $evals/cases" >&2; exit 2; }

fail=0
for case_dir in "$evals"/cases/*/; do
  [ -d "$case_dir" ] || continue
  name="$(basename "$case_dir")"
  [ -f "$case_dir/prompt.txt" ] || { echo "evals: $name missing prompt.txt" >&2; fail=1; }
  [ -x "$case_dir/assert.sh" ] || { echo "evals: $name missing executable assert.sh" >&2; fail=1; }
  [ -f "$case_dir/README.md" ] || { echo "evals: $name missing README.md (what behaviour this guards)" >&2; fail=1; }
done
if [ "$fail" -ne 0 ]; then exit 1; fi

if [ "${EVAL_LIVE:-0}" != "1" ]; then
  bash "$root/scripts/lint-skills.sh" "$root"
  echo "evals: static validation ok ($(ls -d "$evals"/cases/*/ 2>/dev/null | wc -l) cases); set EVAL_LIVE=1 to run against a model"
  exit 0
fi

command -v opencode >/dev/null 2>&1 || { echo "evals: opencode not on PATH" >&2; exit 2; }
[ -n "${EVAL_MODEL:-}" ] || { echo "evals: EVAL_MODEL is required in live mode (pin the model id)" >&2; exit 2; }
trials="${EVAL_TRIALS:-2}"
version="$(opencode --version 2>/dev/null || echo unknown)"
results="$evals/results.jsonl"
overall=0
for case_dir in "$evals"/cases/*/; do
  name="$(basename "$case_dir")"
  if [ -n "${EVAL_FILTER:-}" ] && [ "$name" != "$EVAL_FILTER" ]; then continue; fi
  fixture="$evals/fixtures/$name"
  [ -d "$fixture" ] || { echo "evals: $name has no fixtures/$name repo" >&2; overall=1; continue; }
  for trial in $(seq 1 "$trials"); do
    work="$(mktemp -d)"
    cp -a "$fixture/." "$work/"
    git -C "$work" init -q
    git -C "$work" config user.email eval@example.test
    git -C "$work" config user.name Eval
    git -C "$work" add -A >/dev/null 2>&1 || true
    git -C "$work" commit -qm "fixture" >/dev/null 2>&1 || true
    (cd "$work" && opencode run --model "$EVAL_MODEL" --format json "$(cat "$case_dir/prompt.txt")" >"$work/eval.log" 2>&1) || true
    if (cd "$work" && bash "$case_dir/assert.sh" >>"$work/eval.log" 2>&1); then verdict=pass; else verdict=fail; overall=1; fi
    jq -cn --arg case "$name" --arg model "$EVAL_MODEL" --arg version "$version" --argjson trial "$trial" --arg verdict "$verdict" --arg at "$(date -Iseconds)" \
      '{case: $case, model: $model, opencode: $version, trial: $trial, verdict: $verdict, at: $at}' >> "$results"
    echo "evals: $name trial $trial -> $verdict"
    rm -rf "$work"
  done
done
[ "$overall" -eq 0 ] || exit 1
echo "evals: all live cases passed"
