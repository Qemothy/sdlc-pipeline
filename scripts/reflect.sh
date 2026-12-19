#!/usr/bin/env bash
# Post-run reflection helper. Deterministically gathers the evidence a lesson
# may cite (blocked gates, retries, rule-violation findings, review rounds) and
# writes a scaffold to .agent/<issue>/lessons.md. The agent fills the analysis;
# anything enforceable is routed to a check backlog instead of more prose.
#
# Usage: reflect.sh <issue>
set -euo pipefail

issue="${1:?usage: reflect.sh <issue>}"
root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue"
out="$dir/lessons.md"
gates="$dir/reports/gates.json"
run="$dir/run.json"

{
  printf '# Lessons for ticket #%s\n\n' "$issue"
  printf '## Facts (generated)\n'
  if [ -f "$run" ]; then
    printf -- '- status: %s\n- startedAt: %s\n- finishedAt: %s\n' \
      "$(jq -r '.status // "unknown"' "$run")" \
      "$(jq -r '.startedAt // "?"' "$run")" \
      "$(jq -r '.finishedAt // "?"' "$run")"
  fi
  if [ -f "$gates" ]; then
    printf -- '- gates: %s\n' "$(jq -r 'to_entries | map("\(.key)=\(.value.status)") | join(" ")' "$gates")"
    printf -- '- non-pass gates:\n'
    jq -r 'to_entries[] | select(.value.status != "pass") | "  - \(.key): \(.value.status) \(.value.reason // "")"' "$gates"
  fi
  if [ -f "$dir/reviews.json" ]; then
    printf -- '- review rounds: %s\n' "$(jq -r '[.rounds[] | "r\(.round):\(.status)"] | join(" ")' "$dir/reviews.json")"
  fi
  printf '\n## Stumbles (transcript, path:line)\n- \n\n'
  printf '## Rules to add (architecture > types > lint > test > docs last)\n- Rule: \n  - Past mistake it would catch: \n  - Enforcer: lint | type | test | script | gotcha\n  - Failing-on-past-mistake proof: \n\n'
  printf '## Gotchas for docs/agents/gotchas.md\n- <what happened> — <why> — <what to do instead> — <file>\n\n'
  printf '## Proposed skill edits (needs human approval)\n- \n'
} > "$out"
echo "reflect: wrote .agent/$issue/lessons.md (fill the analysis; enforceable lessons go to checks, not prose)"
