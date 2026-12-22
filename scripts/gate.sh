#!/usr/bin/env bash
# Records a pipeline gate with the real clock and the certified head.
# The agent never types the timestamp or the head; this script reads both.
#
# Usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>] [--complexity <simple|medium|complex>]
# Status: pending | pass | fail | blocked | skip
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$script_dir/lib.sh"

issue="${1:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>] [--complexity <simple|medium|complex>]}"
stage="${2:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>] [--complexity <simple|medium|complex>]}"
status="${3:?usage: gate.sh <issue> <stage> <status> [--artifact <path>]... [--reason <text>] [--complexity <simple|medium|complex>]}"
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
complexity=""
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
    --complexity)
      complexity="${2:?--complexity needs simple|medium|complex}"
      shift 2
      ;;
    *)
      echo "gate: unexpected argument '$1'" >&2
      exit 1
      ;;
  esac
done

if [ -n "$complexity" ]; then
  if [ "$stage" != "plan" ]; then
    echo "gate: --complexity is only valid for the plan stage" >&2
    exit 1
  fi
  case "$complexity" in
    simple | medium | complex) ;;
    *)
      echo "gate: invalid complexity '$complexity' (simple|medium|complex)" >&2
      exit 1
      ;;
  esac
fi

if [ "$stage" = "plan" ] && [ "$status" = "pass" ] && [ -z "$complexity" ]; then
  echo "gate: plan pass needs --complexity <simple|medium|complex>" >&2
  exit 1
fi

# A mandatory gate is never skipped: an honest stop is `blocked`. Only optional
# stages, non-mandatory (or disabled) audits, and preview/smoke may record
# `skip`, and always with a reason.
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
    smoke | preview) ;;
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

issue_dir="$root/.agent/$issue"
dir="$issue_dir/reports"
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
  pass | fail | skip) head="$(git rev-parse HEAD)" ;;
esac
at="$(date -Iseconds)"

# Record immutable complexity and derived round budget into run.json on plan pass.
if [ "$stage" = "plan" ] && [ "$status" = "pass" ] && [ -n "$complexity" ]; then
  run_file="$issue_dir/run.json"
  existing_complexity=""
  existing_budget=""
  if [ -f "$run_file" ]; then
    existing_complexity="$(jq -r '.complexity // empty' "$run_file" 2>/dev/null || true)"
    existing_budget="$(jq -r '.roundBudget // empty' "$run_file" 2>/dev/null || true)"
    if [ -n "$existing_complexity" ] && [ "$existing_complexity" != "$complexity" ]; then
      echo "gate: complexity is immutable once stamped by plan (existing: $existing_complexity, got: $complexity)" >&2
      exit 1
    fi
  else
    echo '{}' > "$run_file"
  fi
  case "$existing_budget" in
    '' | *[!0-9]*) existing_budget="" ;;
  esac
  if [ -n "$existing_budget" ] && [ "$existing_budget" -ge 1 ]; then
    budget="$existing_budget"
  else
    case "$complexity" in
      simple) default_budget=1 ;;
      medium) default_budget=2 ;;
      complex) default_budget=3 ;;
    esac
    budget="$(sdlc_config_get ".gates.complexityRounds.$complexity" "$default_budget")"
    case "$budget" in
      '' | *[!0-9]*) budget="$default_budget" ;;
    esac
    [ "$budget" -ge 1 ] || budget="$default_budget"
  fi
  tmp_run="$(mktemp "$issue_dir/.run.json.XXXXXX")"
  jq --arg c "$complexity" --argjson b "$budget" '.complexity = $c | .roundBudget = $b' "$run_file" > "$tmp_run"
  mv "$tmp_run" "$run_file"
fi

# A review pass is only real when all configured families named the reviewed head
# (and any final-round fix delta after round N passed check + test).
if [ "$stage" = "review" ]; then
  case "$status" in
    pass | fail)
      ledger="$issue_dir/reviews.json"
      review_head="$(jq -r '[.rounds[]] | last | .head // empty' "$ledger" 2>/dev/null || true)"
      if [ -z "$review_head" ]; then
        echo "gate: no review round recorded; run .agents/pipeline/scripts/review-round.sh start $issue <head>" >&2
        exit 1
      fi
      if [ "$status" = "pass" ]; then
        bash "$root/.agents/pipeline/scripts/verify-reviews.sh" "$issue" "$head"
        if [ "$head" != "$review_head" ]; then
          bash "$root/.agents/pipeline/scripts/review-round.sh" close "$issue" "$review_head" pass --fixed-head "$head"
        else
          bash "$root/.agents/pipeline/scripts/review-round.sh" close "$issue" "$review_head" pass
        fi
      else
        bash "$root/.agents/pipeline/scripts/review-round.sh" close "$issue" "$review_head" fail
      fi
      ;;
  esac
fi

artifacts_json='[]'
if [ ${#artifacts[@]} -gt 0 ]; then
  artifacts_json="$(printf '%s\n' "${artifacts[@]}" | jq -R . | jq -s .)"
fi

record_audit_wave() {
  [ "$is_audit" -eq 1 ] || return 0
  case "$status" in
    pass | fail) ;;
    *) return 0 ;;
  esac
  local audit_file="$issue_dir/audit-rounds.json"
  local max_rounds
  max_rounds="$(sdlc_round_budget "$issue")"
  [ -f "$audit_file" ] || printf '{"waves":[]}\n' > "$audit_file"
  if jq -e --arg h "$head" '(.waves // []) | index($h) != null' "$audit_file" >/dev/null 2>&1; then
    return 0
  fi
  local used
  used="$(jq -r '(.waves // []) | length' "$audit_file")"
  if [ "$used" -ge "$max_rounds" ]; then
    echo "gate: audit round budget ($max_rounds) exhausted; apply final-round fixes, pass check+test, and stamp review pass" >&2
    return 1
  fi
  local tmp_a
  tmp_a="$(mktemp "$issue_dir/.audit-rounds.json.XXXXXX")"
  jq --arg h "$head" '.waves = ((.waves // []) + [$h])' "$audit_file" > "$tmp_a"
  mv "$tmp_a" "$audit_file"
}

update_gates_file() {
  record_audit_wave || return 1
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

echo "gate: $stage $status at $at${head:+ head $head}${complexity:+ complexity $complexity}"
