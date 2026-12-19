#!/usr/bin/env bash
# Human-facing wrapper around the core quality floor check.
# Usage: quality-scan.sh [base-ref]
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
if ! command -v jq >/dev/null 2>&1; then
  echo "quality-scan: jq is required" >&2
  exit 2
fi
base="${1:-}"
check="$root/.agents/pipeline/checks/quality-floor"
[ -x "$check" ] || { echo "quality-scan: missing check at $check" >&2; exit 2; }
args=(--head HEAD)
if [ -n "$base" ]; then args+=(--base "$base"); fi
set +e
out="$("$check" "${args[@]}")"
code=$?
set -e
if [ "$code" -eq 2 ]; then
  echo "quality-scan: check failed" >&2
  exit 2
fi
if ! printf '%s' "$out" | jq -e '.findings | type == "array"' >/dev/null 2>&1; then
  echo "quality-scan: check produced invalid output" >&2
  exit 2
fi
if [ "$(printf '%s' "$out" | jq '.findings | length')" -gt 0 ]; then
  printf '%s' "$out" | jq -r '.findings[] | "quality-scan: \(.rule) \(.file):\(.line)"'
  exit 1
fi
echo "quality-scan: clean"
