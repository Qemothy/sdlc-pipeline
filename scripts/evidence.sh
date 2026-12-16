#!/usr/bin/env bash
# Runs a command and records reproducible evidence for the gate reports.
# Every entry names the head it ran on, the exact command, its exit code and
# both timestamps, so a later reviewer can see whether the capture still
# matches the diff.
#
# Usage: evidence.sh <issue> <slug> -- <command...>
#
# Writes .agent/<issue>/evidence/<slug>.log and appends one JSON line to
# .agent/<issue>/evidence/manifest.jsonl. Exits with the command's own status.
set -euo pipefail

issue="${1:?usage: evidence.sh <issue> <slug> -- <command...>}"
slug="${2:?usage: evidence.sh <issue> <slug> -- <command...>}"
shift 2

[ "${1:-}" = "--" ] || {
  echo "evidence: expected -- before the command" >&2
  exit 1
}
shift

root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue/evidence"
mkdir -p "$dir"
log="$dir/$slug.log"
manifest="$dir/manifest.jsonl"
head="$(git rev-parse HEAD)"
started="$(date -Iseconds)"
command=""
for arg in "$@"; do
  command+="$(printf '%q ' "$arg")"
done
command="${command% }"

set +e
{
  printf '$ %s\n' "$command"
  "$@"
} 2>&1 | tee "$log"
code="${PIPESTATUS[0]}"
set -e

finished="$(date -Iseconds)"
jq -cn \
  --arg head "$head" \
  --arg slug "$slug" \
  --arg command "$command" \
  --argjson exit "$code" \
  --arg started "$started" \
  --arg finished "$finished" \
  --arg log "${log#"$root"/}" \
  '{head: $head, slug: $slug, command: $command, exit: $exit, startedAt: $started, finishedAt: $finished, log: $log}' \
  >> "$manifest"

exit "$code"
