#!/usr/bin/env bash
# Human-facing wrapper around the core security check. Keeps the diff secret
# scan contract: findings print rule + location only, never the matched text.
# Usage: security-scan.sh [base-ref]
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
manifest="$root/.agents/sdlc.json"
if ! command -v jq >/dev/null 2>&1; then
  echo "security-scan: jq is required" >&2
  exit 2
fi
base="${1:-}"
check="$root/.agents/pipeline/checks/security-scan"
[ -x "$check" ] || { echo "security-scan: missing check at $check" >&2; exit 2; }
args=(--head HEAD)
if [ -n "$base" ]; then args+=(--base "$base"); fi
set +e
out="$("$check" "${args[@]}")"
code=$?
set -e
if [ "$code" -eq 2 ]; then
  exit 2
fi
if ! printf '%s' "$out" | jq -e '.findings | type == "array"' >/dev/null 2>&1; then
  echo "security-scan: check produced invalid output" >&2
  exit 2
fi
if [ "$(printf '%s' "$out" | jq '.findings | length')" -gt 0 ]; then
  printf '%s' "$out" | jq -r '.findings[] | "security-scan: \(.rule) \(.file):\(.line)"' >&2
  exit 1
fi
echo "security-scan: clean"
