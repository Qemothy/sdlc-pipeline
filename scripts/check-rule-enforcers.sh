#!/usr/bin/env bash
# Verifies the rule-to-enforcer table (docs/rule-enforcers.md).
# Every row names a rule and either a deterministic enforcer path that exists
# and is referenced by tests, or the literal "judgement" (an explicitly
# non-deterministic rule). A deterministic rule with no enforcer fails CI.
#
# Usage: check-rule-enforcers.sh [pipeline-root]
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
table="$root/docs/rule-enforcers.md"
[ -f "$table" ] || { echo "rule-enforcers: missing docs/rule-enforcers.md" >&2; exit 1; }
fail=0
rows=0
while IFS= read -r line; do
  case "$line" in
  '|'*'|'*) ;;
  *) continue ;;
  esac
  case "$line" in
  *'---'* | *'Rule'*'|'*'Enforcer'*) continue ;;
  esac
  rows=$((rows + 1))
  enforcer="$(printf '%s\n' "$line" | awk -F'|' '{gsub(/^[ \t`]+|[ \t`]+$/, "", $3); sub(/[ \t(].*$/, "", $3); print $3}')"
  if [ "$enforcer" = "judgement" ]; then
    continue
  fi
  if [ -z "$enforcer" ]; then
    echo "rule-enforcers: row has no enforcer: $line" >&2
    fail=1
    continue
  fi
  if [ ! -e "$root/$enforcer" ]; then
    echo "rule-enforcers: enforcer '$enforcer' does not exist" >&2
    fail=1
    continue
  fi
  if ! grep -rqs -- "$(basename "$enforcer")" "$root/tests" 2>/dev/null; then
    echo "rule-enforcers: enforcer '$enforcer' has no test in tests/" >&2
    fail=1
  fi
done < "$table"
if [ "$rows" -eq 0 ]; then
  echo "rule-enforcers: table has no rows" >&2
  fail=1
fi
[ "$fail" -eq 0 ] || exit 1
echo "rule-enforcers: ok ($rows rules)"
