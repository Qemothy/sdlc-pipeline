#!/usr/bin/env bash
# Captures a green baseline before slice 1 in a worktree: runs the manifest's
# unit command at the ticket base and records the result in
# .agent/<issue>/baseline.json. A red baseline is a pre-existing failure: the
# run is blocked before the implementer can be blamed for it.
#
# Usage: baseline.sh <issue>
set -euo pipefail

issue="${1:?usage: baseline.sh <issue>}"
root="$(git rev-parse --show-toplevel)"
manifest="$root/.agents/sdlc.json"
[ -f "$manifest" ] || { echo "baseline: missing .agents/sdlc.json" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "baseline: jq is required" >&2; exit 2; }
unit="$(jq -r '.commands.unit // empty' "$manifest")"
[ -n "$unit" ] || { echo "baseline: commands.unit is not configured" >&2; exit 1; }
dir="$root/.agent/$issue"
mkdir -p "$dir"
head="$(git rev-parse HEAD)"
started="$(date -Iseconds)"
set +e
log="$(cd "$root" && bash -c "$unit" 2>&1)"
code=$?
set -e
printf '%s\n' "$log" > "$dir/evidence/baseline.log" 2>/dev/null || { mkdir -p "$dir/evidence"; printf '%s\n' "$log" > "$dir/evidence/baseline.log"; }
jq -n --arg head "$head" --arg cmd "$unit" --argjson exit "$code" --arg at "$started" \
  '{head: $head, command: $cmd, exit: $exit, at: $at, green: ($exit == 0)}' > "$dir/baseline.json"
if [ "$code" -ne 0 ]; then
  echo "baseline: pre-existing failure at $head (unit command exited $code); fix on main before running this ticket" >&2
  exit 1
fi
echo "baseline: green at ${head:0:7}"
