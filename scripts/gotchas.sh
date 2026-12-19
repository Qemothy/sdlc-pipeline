#!/usr/bin/env bash
# Consumer-repo gotchas ledger (docs/agents/gotchas.md).
# Each gotcha: what happened — why — what to do instead — file — recorded date.
# "Same mistake twice -> add a check, not more prose": a gotcha that has an
# enforcer names it; an expired gotcha is reported stale.
#
# Usage:
#   gotchas.sh add "<what happened>" "<why>" "<instead>" "<file>" [--check <path>]
#   gotchas.sh list
#   gotchas.sh check [--max-age-days 90]
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
file="$root/docs/agents/gotchas.md"
cmd="${1:-list}"
case "$cmd" in
add)
  what="${2:?what happened}"; why="${3:?why}"; instead="${4:?what to do instead}"; where="${5:?file}"
  check=""
  shift 5 || { echo "usage: gotchas.sh add <what> <why> <instead> <file> [--check <path>]" >&2; exit 2; }
  if [ "${1:-}" = "--check" ]; then
    check="${2:?--check needs a path}"
    [ -f "$root/$check" ] || { echo "gotchas: enforcer path '$check' does not exist" >&2; exit 2; }
  fi
  mkdir -p "$(dirname "$file")"
  [ -f "$file" ] || printf '# Gotchas\n\nMistakes agents made here, and the check that now prevents each one.\n\n| Date | What happened | Why | Do instead | File | Check |\n|---|---|---|---|---|---|\n' > "$file"
  printf '| %s | %s | %s | %s | `%s` | %s |\n' "$(date -u +%F)" "$what" "$why" "$instead" "$where" "${check:+$(printf '`%s`' "$check")}" >> "$file"
  echo "gotchas: recorded"
  ;;
list)
  [ -f "$file" ] || { echo "gotchas: none"; exit 0; }
  cat "$file"
  ;;
check)
  max_age=90
  [ "${2:-}" = "--max-age-days" ] && max_age="${3:?days}"
  [ -f "$file" ] || { echo "gotchas: ok (no file)"; exit 0; }
  fail=0
  now="$(date -u +%s)"
  while IFS='|' read -r _ date what why instead where check _; do
    date="$(printf '%s' "$date" | tr -d ' ')"
    [[ "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
    where="$(printf '%s' "$where" | tr -d ' `')"
    check="$(printf '%s' "$check" | tr -d ' `')"
    if [ -n "$where" ] && [ ! -e "$root/$where" ]; then
      echo "gotchas: stale entry, file '$where' no longer exists: $what" >&2
      fail=1
    fi
    if [ -n "$check" ] && [ ! -e "$root/$check" ]; then
      echo "gotchas: enforcer '$check' is missing: $what" >&2
      fail=1
    fi
    age=$(( (now - $(date -u -d "$date" +%s 2>/dev/null || echo "$now")) / 86400 ))
    if [ "$age" -gt "$max_age" ] && [ -z "$check" ]; then
      echo "gotchas: entry older than ${max_age}d has no check: $what" >&2
      fail=1
    fi
  done < "$file"
  [ "$fail" -eq 0 ] || exit 1
  echo "gotchas: ok"
  ;;
*)
  echo "usage: gotchas.sh add ... | list | check" >&2
  exit 2
  ;;
esac
