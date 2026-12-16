#!/usr/bin/env bash
# Verifies every AC id in the ticket body appears in the test report.
# Usage: ac-trace.sh <issue> <report-path>
set -euo pipefail

issue="${1:?usage: ac-trace.sh <issue> <report>}"
report="${2:?usage: ac-trace.sh <issue> <report>}"

[ -f "$report" ] || { echo "ac-trace: missing report $report"; exit 1; }

root="$(git rev-parse --show-toplevel)"
sdlc="$root/.agents/pipeline/bin/sdlc"
[ -x "$sdlc" ] || { echo "ac-trace: missing $sdlc" >&2; exit 2; }

if ! body="$(SDLC_ROOT="$root" "$sdlc" tickets view "$issue" --json 2>/dev/null | jq -r '.body // ""')"; then
  echo "ac-trace: tickets adapter could not read $issue" >&2
  exit 2
fi
acs="$(printf '%s\n' "$body" | grep -oE 'AC[0-9]+' | sort -u || true)"
if [ -z "$acs" ]; then
  echo "ac-trace: ticket $issue has no AC ids (AC1, AC2, ...)"
  exit 1
fi

missing=0
while IFS= read -r ac; do
  if ! grep -qE "(^|[^A-Za-z0-9])${ac}([^0-9]|$)" "$report"; then
    echo "ac-trace: $ac not covered in $report"
    missing=1
  fi
done <<< "$acs"

if [ "$missing" -ne 0 ]; then
  exit 1
fi

echo "ac-trace: complete ($(echo "$acs" | tr '\n' ' '))"
