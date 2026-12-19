#!/usr/bin/env bash
# Human-facing wrapper around the UI token check.
# Usage: ui-values.sh [base-ref]
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
check="$root/.agents/pipeline/checks/ui-values"
[ -x "$check" ] || { echo "ui-values: missing check at $check" >&2; exit 2; }
base="${1:-}"
args=(--head HEAD)
if [ -n "$base" ]; then args+=(--base "$base"); fi
set +e
out="$("$check" "${args[@]}")"
code=$?
set -e
if [ "$code" -eq 2 ]; then exit 2; fi
if ! printf '%s' "$out" | jq -e '.findings | type == "array"' >/dev/null 2>&1; then
  echo "ui-values: check produced invalid output" >&2
  exit 2
fi
if [ "$(printf '%s' "$out" | jq '.findings | length')" -gt 0 ]; then
  printf '%s' "$out" | jq -r '.findings[] | "ui-values: \(.rule) \(.file):\(.line)"' >&2
  exit 1
fi
echo "ui-values: clean"
