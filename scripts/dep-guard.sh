#!/usr/bin/env bash
# Human-facing wrapper around the dependency guard.
# Usage: dep-guard.sh [base-ref]
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
check="$root/.agents/pipeline/checks/dep-guard"
[ -x "$check" ] || { echo "dep-guard: missing check at $check" >&2; exit 2; }
base="${1:-}"
args=(--head HEAD)
if [ -n "$base" ]; then args+=(--base "$base"); fi
set +e
out="$("$check" "${args[@]}")"
code=$?
set -e
if [ "$code" -eq 2 ]; then exit 2; fi
if ! printf '%s' "$out" | jq -e '.findings | type == "array"' >/dev/null 2>&1; then
  echo "dep-guard: check produced invalid output" >&2
  exit 2
fi
if [ "$(printf '%s' "$out" | jq '.findings | length')" -gt 0 ]; then
  printf '%s' "$out" | jq -r '.findings[] | if (.detail // "") != "" then "dep-guard: \(.detail)" else "dep-guard: \(.rule) \(.file):\(.line)" end' >&2
  exit 1
fi
echo "dep-guard: clean"
