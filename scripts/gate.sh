#!/usr/bin/env bash
# Records a pipeline gate with the real clock and the certified head.
# The agent never types the timestamp or the head; this script reads both.
#
# Usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>]
# Status: pending | pass | fail | blocked | skip
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$script_dir/lib.sh"

issue="${1:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>]}"
stage="${2:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>]}"
status="${3:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>]}"
shift 3

case "$status" in
  pending | pass | fail | blocked | skip) ;;
  *)
    echo "gate: unknown status '$status' (pending|pass|fail|blocked|skip)" >&2
    exit 1
    ;;
esac

root="$(git rev-parse --show-toplevel)"

# The 9 core stages plus any audit declared in resolved .audits (defaults to
# security, adversarial, ux, code-simplification). A typo must not invent a gate
# that handoff never sees.
is_audit=0
audit_enabled=true
audit_mandatory=false
case "$stage" in
  intake | plan | implement | check | test | review | preview | smoke | pr) ;;
  *)
    audits_json="$(sdlc_config_get ".audits" "[]")"
    audit_entry="$(printf '%s' "$audits_json" | jq -c --arg s "$stage" '[.[]? | select(type == "object" and .id == $s)] | first // empty' 2>/dev/null || true)"
    if [ -n "$audit_entry" ]; then
      is_audit=1
      audit_enabled="$(printf '%s' "$audit_entry" | jq -r 'if .enabled == false then "false" else "true" end')"
      audit_mandatory="$(printf '%s' "$audit_entry" | jq -r 'if .mandatory == true then "true" else "false" end')"
    else
      echo "gate: unknown stage '$stage' (core stages or a configured .audits[].id)" >&2
      exit 1
    fi
    ;;
esac

artifacts=()
reason=""
while [ $# -gt 0 ]; do
  case "$1" in
    --artifact)
      artifacts+=("${2:?--artifact needs a path}")
      shift 2
      ;;
    --reason)
      reason="${2:?--reason needs text}"
      shift 2
      ;;
    *)
      echo "gate: unexpected argument '$1'" >&2
      exit 1
      ;;
  esac
done

# A mandatory gate is never skipped: an honest stop is `blocked`. Only the
# optional stages, non-mandatory (or disabled) audits, and a preview on an
# intended docs-only change, may record `skip`, and always with a reason.
if [ "$status" = "skip" ]; then
  if [ -z "$reason" ]; then
    echo "gate: skip needs --reason" >&2
    exit 1
  fi
  if [ "$is_audit" -eq 1 ]; then
    if [ "$audit_enabled" = "true" ] && [ "$audit_mandatory" = "true" ]; then
      echo "gate: $stage is a mandatory gate and cannot be skipped; record blocked with the reason, or pass it" >&2
      exit 1
    fi
  else
    case "$stage" in
    smoke) ;;
    preview)
      if ! printf '%s' "$reason" | grep -qi 'docs-only'; then
        _gate_profile="$(sdlc_config_get ".profile" "web-app")"
        _gate_tier="$(sdlc_config_get ".environment.tier" "ephemeral")"
        case "$_gate_profile" in
          library | cli) ;;
          *)
            if [ "$_gate_tier" != "none" ]; then
              echo "gate: preview skip is only for an intended docs-only change or a profile/tier without previews; name 'docs-only' in the reason" >&2
              exit 1
            fi
            ;;
        esac
      fi
      ;;
    *)
      echo "gate: $stage is a mandatory gate and cannot be skipped; record blocked with the reason, or pass it" >&2
      exit 1
      ;;
    esac
  fi
fi

if [ "$status" = "pass" ] && [ ${#artifacts[@]} -eq 0 ]; then
  echo "gate: pass needs --artifact (the report or body this gate certifies)" >&2
  exit 1
fi

# A stage disabled by the manifest cannot be stamped pass: record skip with a
# reason instead. This keeps each stage skill from restating the switch.
if [ "$status" = "pass" ]; then
  if [ "$is_audit" -eq 1 ]; then
    if [ "$audit_enabled" = "false" ]; then
      echo "gate: $stage is disabled (enabled=false or .gates.$stage=false); record a skip with a reason" >&2
      exit 1
    fi
  elif [ "$stage" = "smoke" ] && [ "$(sdlc_manifest_get ".gates.smoke" "")" = "false" ]; then
    echo "gate: smoke is disabled by .gates.smoke=false; record a skip with a reason" >&2
    exit 1
  fi
fi

dir="$root/.agent/$issue/reports"
file="$dir/gates.json"
mkdir -p "$dir"

for artifact in "${artifacts[@]}"; do
  if [ ! -f "$artifact" ]; then
    echo "gate: $stage is $status but artifact is missing: $artifact" >&2
    exit 1
  fi
done

head=""
case "$status" in
  pass | fail) head="$(git rev-parse HEAD)" ;;
esac
at="$(date -Iseconds)"

# A review pass is only real when all configured families named the current head
# (or a docs-only delta after their round head).
if [ "$stage" = "review" ]; then
  case "$status" in
    pass | fail)
      ledger="$root/.agent/$issue/reviews.json"
      review_head="$(jq -r '[.rounds[]] | last | .head // empty' "$ledger" 2>/dev/null || true)"
      if [ -z "$review_head" ]; then
        echo "gate: no review round recorded; run .agents/pipeline/scripts/review-round.sh start $issue <head>" >&2
        exit 1
      fi
      if [ "$status" = "pass" ]; then
        bash "$root/.agents/pipeline/scripts/verify-reviews.sh" "$issue" "$head"
      fi
      bash "$root/.agents/pipeline/scripts/review-round.sh" close "$issue" "$review_head" "$status"
      ;;
  esac
fi

artifacts_json='[]'
if [ ${#artifacts[@]} -gt 0 ]; then
  artifacts_json="$(printf '%s\n' "${artifacts[@]}" | jq -R . | jq -s .)"
fi

update_gates_file() {
  [ -f "$file" ] || echo '{}' > "$file"
  local tmp
  tmp="$(mktemp "$dir/.gates.json.XXXXXX")"
  jq \
    --arg stage "$stage" \
    --arg status "$status" \
    --arg at "$at" \
    --arg head "$head" \
    --arg reason "$reason" \
    --argjson artifacts "$artifacts_json" \
    '
    .[$stage] = ((.[$stage] // {}) + {status: $status, at: $at}
      + (if $head == "" then {} else {head: $head} end)
      + (if $reason == "" then {} else {reason: $reason} end)
      + (if ($artifacts | length) > 0 then {artifacts: $artifacts} else {} end))
    ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

lockfile="$dir/.gates.lock"
if command -v flock >/dev/null 2>&1; then
  (
    flock -x 9
    update_gates_file
  ) 9>"$lockfile"
else
  lockdir="$dir/.gates.lock.d"
  waited=0
  while ! mkdir "$lockdir" 2>/dev/null; do
    sleep 0.05
    waited=$((waited + 1))
    if [ "$waited" -ge 200 ]; then
      echo "gate: timed out waiting for lock $lockdir" >&2
      exit 1
    fi
  done
  rc=0
  update_gates_file || rc=$?
  rmdir "$lockdir" 2>/dev/null || true
  [ "$rc" -eq 0 ] || exit "$rc"
fi

echo "gate: $stage $status at $at${head:+ head $head}"
