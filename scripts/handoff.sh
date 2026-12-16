#!/usr/bin/env bash
# The only sanctioned path to a ready run. Verifies every gate, records the
# status, and marks the PR ready only when verification passes.
#
# A blocked gate is a hard stop: there is no override. On failure the run is
# recorded `blocked` and the PR is left as a draft.
#
# Usage: handoff.sh <issue> [--check]
#   --check  verify and record the status, but never touch the PR
set -euo pipefail

usage() {
  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

issue="${1:-}"
[ -n "$issue" ] || usage
case "$issue" in
  */* | *' '*) usage ;;
esac
shift

check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) check=1 ;;
    *) usage ;;
  esac
  shift
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(git rev-parse --show-toplevel)"
# shellcheck source=lib.sh
source "$script_dir/lib.sh"
dir="$root/.agent/$issue"
run="$dir/run.json"
[ -f "$run" ] || {
  echo "handoff: missing .agent/$issue/run.json" >&2
  exit 1
}

record() {
  local status="$1" at
  at="$(date -Iseconds)"
  local tmp
  tmp="$(mktemp)"
  jq --arg status "$status" --arg at "$at" \
    '.status = $status | .handoffAt = $at' "$run" > "$tmp"
  mv "$tmp" "$run"
}

if ! bash "$script_dir/verify-handoff.sh" "$issue"; then
  record blocked
  echo "handoff: blocked at $(jq -r '.head // "HEAD"' "$run" | cut -c1-7); the PR stays draft." >&2
  echo "handoff: fix the failing gate and rerun; there is no override." >&2
  exit 1
fi

if [ "$check" -eq 1 ]; then
  record ready
  echo "handoff: verified $(jq -r '.head // "HEAD"' "$run" | cut -c1-7) (PR untouched)"
  exit 0
fi

pr="$(jq -r '.pr // empty' "$run")"
if [ -z "$pr" ] || [ "$pr" = "null" ]; then
  record blocked
  echo "handoff: run.json has no pr number; create the PR before handoff" >&2
  exit 1
fi

if ! sdlc_dispatch codehost pr ready "$pr"; then
  record blocked
  echo "handoff: codehost pr ready $pr failed; the run is blocked" >&2
  exit 1
fi

record ready
echo "handoff: ready at $(jq -r '.head // "HEAD"' "$run" | cut -c1-7) (PR #$pr)"
