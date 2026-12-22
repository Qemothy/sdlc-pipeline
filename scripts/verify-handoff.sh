#!/usr/bin/env bash
# Verifies a run is actually ready to hand off: the branch, the head, every
# gate and all configured review reports agree with each other and with run.json.
#
# Usage: verify-handoff.sh <issue>
set -euo pipefail

issue="${1:?usage: verify-handoff.sh <issue>}"
root="$(git rev-parse --show-toplevel)"
# shellcheck source=../../../scripts/delta-classify.sh
source "$root/.agents/pipeline/scripts/delta-classify.sh"
source "$root/.agents/pipeline/scripts/lib.sh"
dir="$root/.agent/$issue"
run="$dir/run.json"
gates="$dir/reports/gates.json"
fail=0

[ -f "$run" ] || {
  echo "handoff: missing .agent/$issue/run.json" >&2
  exit 1
}
[ -f "$gates" ] || {
  echo "handoff: missing .agent/$issue/reports/gates.json" >&2
  exit 1
}

# A ready status is a certification, not a label: only handoff.sh writes it.
run_status="$(jq -r '.status // empty' "$run")"
if [ "$run_status" = "ready" ] && [ -z "$(jq -r '.handoffAt // empty' "$run")" ]; then
  echo "handoff: status is ready but no handoff record; run .agents/pipeline/scripts/handoff.sh $issue" >&2
  fail=1
fi

# The ledger is the run index: every core stage plus every configured audit
# must be present, and no unknown stage may stand in for one that was skipped.
audits_json="$(sdlc_config_get ".audits" "[]")"
audit_all="$(printf '%s' "$audits_json" | jq -c '[.[]? | select(type == "object" and (.id | type) == "string") | .id]' 2>/dev/null || echo '[]')"
audit_mandatory="$(printf '%s' "$audits_json" | jq -c '[.[]? | select(type == "object" and (.id | type) == "string" and .enabled != false and .mandatory == true) | .id]' 2>/dev/null || echo '[]')"
audit_optional="$(printf '%s' "$audits_json" | jq -c '[.[]? | select(type == "object" and (.id | type) == "string" and (.enabled == false or (.mandatory != true and .blocking != false))) | .id]' 2>/dev/null || echo '[]')"
required_stages="$(jq -cn --argjson c "$audit_all" '["intake","plan","implement","check","test","review","preview","smoke","pr"] + $c')"
missing_stages="$(jq -r --argjson required "$required_stages" '$required - keys | .[]' "$gates")"
if [ -n "$missing_stages" ]; then
  printf 'handoff: missing gate stage(s):\n%s\n' "$missing_stages" >&2
  fail=1
fi
unknown_stages="$(jq -r --argjson required "$required_stages" 'keys - $required | .[]' "$gates")"
if [ -n "$unknown_stages" ]; then
  printf 'handoff: unknown gate stage(s):\n%s\n' "$unknown_stages" >&2
  fail=1
fi

# A passing gate names the report it certifies. Without it the ledger cannot
# be traced back to evidence.
unbacked="$(jq -r '
  to_entries[]
  | select(.value.status == "pass" and ((.value.artifacts // []) | length == 0))
  | .key
' "$gates")"
if [ -n "$unbacked" ]; then
  printf 'handoff: pass without an artifact:\n%s\n' "$unbacked" >&2
  fail=1
fi

# The run clock and the gate clock must agree. A hand-typed start time that
# lands after its own gates (or after the finish) is a corrupt record.
started_epoch=""
finished_epoch=""
started_at="$(jq -r '.startedAt // empty' "$run")"
finished_at="$(jq -r '.finishedAt // empty' "$run")"
if [ -n "$started_at" ]; then
  started_epoch="$(date -d "$started_at" +%s 2>/dev/null || true)"
  if [ -z "$started_epoch" ]; then
    echo "handoff: run.json startedAt '$started_at' is not a date" >&2
    fail=1
  fi
fi
if [ -n "$finished_at" ]; then
  finished_epoch="$(date -d "$finished_at" +%s 2>/dev/null || true)"
  if [ -z "$finished_epoch" ]; then
    echo "handoff: run.json finishedAt '$finished_at' is not a date" >&2
    fail=1
  fi
fi
if [ -n "$started_epoch" ] && [ -n "$finished_epoch" ] && [ "$started_epoch" -gt "$finished_epoch" ]; then
  echo "handoff: run.json startedAt ($started_at) is after finishedAt ($finished_at)" >&2
  fail=1
fi
if [ -n "$started_epoch" ]; then
  bad_clock="$(while IFS=$'\t' read -r key at; do
    [ -n "$at" ] || continue
    epoch="$(date -d "$at" +%s 2>/dev/null || true)"
    [ -n "$epoch" ] || continue
    if [ "$epoch" -lt "$started_epoch" ]; then
      printf '%s: %s is before startedAt\n' "$key" "$at"
    elif [ -n "$finished_epoch" ] && [ "$epoch" -gt "$finished_epoch" ]; then
      printf '%s: %s is after finishedAt\n' "$key" "$at"
    fi
  done < <(jq -r 'to_entries[] | "\(.key)\t\(.value.at // "")"' "$gates"))"
  if [ -n "$bad_clock" ]; then
    printf 'handoff: gate clock disagrees with run.json:\n%s\n' "$bad_clock" >&2
    fail=1
  fi
fi

if [ ! -f "$dir/implement.md" ]; then
  echo "handoff: missing .agent/$issue/implement.md (resume ledger and rulings)" >&2
  fail=1
fi

# The PR body is the human's record. Its closure line is what closes the ticket
# and what a reviewer reads; a body without it strands both.
body="$dir/pr-body.md"
if [ ! -f "$body" ]; then
  echo "handoff: missing .agent/$issue/pr-body.md (the PR body the human merges)" >&2
  fail=1
elif ! closing_pattern="$(sdlc_manifest_get ".tickets.closingPattern" 'closes[[:space:]]+#{{issue}}([^0-9]|$)')" \
  || ! grep -qiE "${closing_pattern//\{\{issue\}\}/$issue}" "$body"; then
  echo "handoff: .agent/$issue/pr-body.md has no closing reference for ticket $issue (expected e.g. 'Closes #$issue'; see .tickets.closingPattern)" >&2
  fail=1
fi

# A smoke report is a map to screenshots. A named file that does not exist is a
# claim sdlc-agent cannot show the human.
missing_shots=""
while IFS= read -r report; do
  [ -n "$report" ] && [ -f "$report" ] || continue
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    [ -f "$dir/$ref" ] || missing_shots+="$report -> $ref"$'\n'
  done < <(grep -oE 'evidence/[A-Za-z0-9._/-]+\.png' "$report" | sort -u || true)
done <<< "$(jq -r '.smoke.artifacts[]? // empty' "$gates" 2>/dev/null || true)"
if [ -n "$missing_shots" ]; then
  printf 'handoff: smoke names screenshots that do not exist:\n%s\n' "$missing_shots" >&2
  fail=1
fi

branch="$(git branch --show-current)"
want_branch="$(jq -r '.branch // empty' "$run")"
if [ -z "$want_branch" ]; then
  echo "handoff: run.json has no branch" >&2
  fail=1
elif [ "$branch" != "$want_branch" ]; then
  echo "handoff: on '$branch' but run.json says '$want_branch'" >&2
  fail=1
fi

head="$(git rev-parse HEAD)"
want_head="$(jq -r '.head // empty' "$run")"
if [ -z "$want_head" ]; then
  echo "handoff: run.json has no head (set it before verifying)" >&2
  fail=1
elif [ "$want_head" != "$head" ]; then
  echo "handoff: run.json.head is ${want_head:0:7} but HEAD is ${head:0:7}" >&2
  fail=1
fi

# Check complexity round budget and final-round batch-fix state.
max_rounds="$(sdlc_round_budget "$issue")"
reviews_ledger="$dir/reviews.json"
audit_rounds_file="$dir/audit-rounds.json"
final_fix_active=0
final_round_head=""
round_heads_json='[]'
if [ -f "$reviews_ledger" ]; then
  round_heads_json="$(jq -c '[.rounds[]? | .head // empty]' "$reviews_ledger" 2>/dev/null || echo '[]')"
  last_round_num="$(jq -r '[.rounds[]] | last | .round // 0' "$reviews_ledger" 2>/dev/null || echo 0)"
  final_round_head="$(jq -r '[.rounds[]] | last | .head // empty' "$reviews_ledger" 2>/dev/null || true)"
  last_fixed_head="$(jq -r '[.rounds[]] | last | .fixedHead // empty' "$reviews_ledger" 2>/dev/null || true)"
  if [ "$last_round_num" -eq "$max_rounds" ] && [ -n "$last_fixed_head" ]; then
    if [ "$last_fixed_head" = "$head" ]; then
      final_fix_active=1
    elif git merge-base --is-ancestor "$last_fixed_head" "$head" 2>/dev/null; then
      ff_delta="$(delta_kind "$last_fixed_head" "$head")"
      case "$ff_delta" in
        docs-only | test-only | none) final_fix_active=1 ;;
      esac
    fi
  fi
fi
if [ -f "$audit_rounds_file" ]; then
  audit_waves="$(jq -r '(.waves // []) | length' "$audit_rounds_file" 2>/dev/null || echo 0)"
  if [ "$audit_waves" -gt "$max_rounds" ]; then
    echo "handoff: audit waves ($audit_waves) exceed complexity round budget ($max_rounds)" >&2
    fail=1
  fi
fi

# Every mandatory gate is pass; the optional stages are pass or a reasoned
# skip. A skipped mandatory gate (an edited ledger) is not a certification.
# When final-round batch fixes were applied at HEAD (check+test green), an
# audit gate that recorded fail at the final round's head is satisfied.
mandatory_gates="$(jq -cn --argjson c "$audit_mandatory" '["intake","plan","implement","check","test","review","pr"] + $c')"
optional_gates="$(jq -cn --argjson c "$audit_optional" '["preview","smoke"] + $c')"
not_passed="$(jq -r --argjson m "$mandatory_gates" --argjson audits "$audit_all" --argjson ff "$final_fix_active" --arg fhead "$final_round_head" '
  to_entries[]
  | select(.key as $k | $m | index($k))
  | select(.value.status != "pass")
  | select(($ff == 1 and (.key as $k | $audits | index($k)) and .value.status == "fail" and .value.head == $fhead) | not)
  | "\(.key): \(.value.status)"
' "$gates")"
if [ -n "$not_passed" ]; then
  printf 'handoff: mandatory gate not passed:\n%s\n' "$not_passed" >&2
  fail=1
fi
optional_bad="$(jq -r --argjson o "$optional_gates" --argjson audits "$audit_all" --argjson ff "$final_fix_active" --arg fhead "$final_round_head" '
  to_entries[]
  | select(.key as $k | $o | index($k))
  | select(.value.status != "pass")
  | select(.value.status != "skip" or ((.value.reason // "") == ""))
  | select(($ff == 1 and (.key as $k | $audits | index($k)) and .value.status == "fail" and .value.head == $fhead) | not)
  | "\(.key): \(.value.status)"
' "$gates")"
if [ -n "$optional_bad" ]; then
  printf 'handoff: optional gate neither passed nor skipped with a reason:\n%s\n' "$optional_bad" >&2
  fail=1
fi

# A pass stamped for another head is stale evidence unless the later delta is
# docs/evidence-only (no re-run needed) or test-only (the affected test tier
# must have a passing command recorded at the final head). Only the gates that
# certify the final tree are compared; intake/plan/implement legitimately
# predate the last commit.
has_passing_test_evidence() {
  local manifest="$dir/evidence/manifest.jsonl"
  [ -f "$manifest" ] || return 1
  jq -s -e --arg h "$head" '
    map(select(
      .head == $h
      and (
        ((.category // "") | test("^(unit|integration|e2e|test|coverage)$"))
        or ((.commandId // "") | test("unit|integration|e2e|test|coverage"; "i"))
        or ((.slug + " " + .command) | test("test|unit|integration|e2e|coverage"; "i"))
      )
    )) as $runs
    | select(($runs | length) > 0 and ($runs[-1].exit == 0))
  ' "$manifest" >/dev/null
}

final_gates="$(jq -cn --argjson c "$audit_all" '["check","test","review","preview","smoke"] + $c')"
disabled_gates="$(printf '%s' "$audits_json" | jq -c '[.[]? | select(type == "object" and (.id | type) == "string" and .enabled == false) | .id]' 2>/dev/null || echo '[]')"
if [ "$(sdlc_manifest_get ".gates.smoke" "")" = "false" ]; then
  disabled_gates="$(jq -cn --argjson d "$disabled_gates" '$d + ["smoke"]')"
fi
stale=""
while IFS=$'\t' read -r key gate_head; do
  [ -n "$key" ] || continue
  gate_head="${gate_head:-$head}"
  [ "$gate_head" = "$head" ] && continue
  # Audit gates stamped at a recorded verification round head carry forward
  # when later rounds only re-run affected audits or after final-round fixes.
  if jq -e --arg k "$key" --arg h "$gate_head" --argjson audits "$audit_all" --argjson rheads "$round_heads_json" \
    '($audits | index($k) != null) and ($rheads | index($h) != null)' >/dev/null 2>&1 <<< 'null'; then
    continue
  fi
  if ! git merge-base --is-ancestor "$gate_head" "$head" 2>/dev/null; then
    stale+="$key: $gate_head (not an ancestor of ${head:0:7})"$'\n'
    continue
  fi
  kind="$(delta_kind "$gate_head" "$head")"
  case "$kind" in
  docs-only) continue ;;
  test-only)
    if [ "$key" = "test" ] && ! has_passing_test_evidence; then
      stale+="$key: $gate_head (test-only delta needs passing test evidence at ${head:0:7})"$'\n'
    fi
    ;;
  *)
    stale+="$key: $gate_head ($kind delta after the gate)"$'\n'
    ;;
  esac
done < <(jq -r --argjson final "$final_gates" --argjson disabled "$disabled_gates" '
  to_entries[]
  | select(.key as $key | $final | index($key))
  | select((.value.status == "pass") or (.value.status == "skip" and ((.key as $key | $disabled | index($key)) | not)))
  | [.key, (.value.head // "")] | @tsv
' "$gates")
if [ -n "$stale" ]; then
  printf 'handoff: gate stamped for another head:\n%s' "$stale" >&2
  fail=1
fi

# The check stamp is the agent's word. The floor is re-run here, against the
# base this ticket was built on, so a suppression, a deleted test or a lowered
# bar cannot ride on an earlier green stamp.
floor_base="$(jq -r '.head // empty' "$dir/predecessor.json" 2>/dev/null || true)"
if [ -z "$floor_base" ]; then
  floor_base="$(git merge-base "$(sdlc_base_ref)" "$head" 2>/dev/null || true)"
fi
if [ -z "$floor_base" ]; then
  echo "handoff: cannot resolve a base for the floor scan ($(sdlc_base_ref))" >&2
  fail=1
fi
if [ -n "$floor_base" ]; then
  governance="$(sdlc_config_get ".governance.ruleEdits" "forbid")"
  if [ "$governance" = "flag-for-human" ]; then
    resolved_rules="$(sdlc_config_resolve 2>/dev/null || echo '{}')"
    mapfile -t rule_patterns < <(printf '%s' "$resolved_rules" | jq -r '((.quality.protectedFiles // []) + (.quality.agentProtectedPaths // []))[]?')
    rule_files=""
    if [ "${#rule_patterns[@]}" -gt 0 ]; then
      while IFS= read -r changed_file; do
        [ -n "$changed_file" ] || continue
        if sdlc_matches_any "$changed_file" "${rule_patterns[@]}"; then
          rule_files+="$changed_file"$'\n'
        fi
      done < <(git diff --name-only "$floor_base"...HEAD)
    fi
    if [ -n "$rule_files" ]; then
      rules_label="$(sdlc_config_get ".governance.rulesLabel" "needs-human-rules-review")"
      echo "handoff: rule/config change(s) require human rules review ($rules_label):" >&2
      printf '%s' "$rule_files" | sed 's/^/  - /' >&2
      pr_for_label="$(jq -r '.pr // empty' "$run" 2>/dev/null || true)"
      if [ -n "$pr_for_label" ] && [ -x "$root/.agents/pipeline/bin/sdlc" ]; then
        if ! sdlc_dispatch codehost pr label "$pr_for_label" --add "$rules_label" >/dev/null 2>&1; then
          echo "handoff: add label '$rules_label' to PR #$pr_for_label manually (codehost pr.label unavailable)" >&2
        fi
      fi
    fi
  fi
fi
if [ -n "$floor_base" ]; then
  check_err="$(mktemp)"
  set +e
  check_json="$(sdlc_dispatch check run --stage floor --base "$floor_base" --head "$head" 2>"$check_err")"
  check_rc=$?
  set -e
  if [ "$check_rc" -eq 2 ]; then
    echo "handoff: check run failed closed at ${head:0:7}: $(tr '\n' ' ' < "$check_err")" >&2
    fail=1
  elif [ "$check_rc" -ne 0 ]; then
    echo "handoff: re-running core, pack and consumer checks at ${head:0:7} found findings (there is no waiver):" >&2
    if printf '%s' "$check_json" | jq -e '.findings | type == "array"' >/dev/null 2>&1; then
      printf '%s' "$check_json" | jq -r '.findings[] | "  \(.check // "core"): \(.rule) \(.file):\(.line)"' >&2
    else
      cat "$check_err" >&2
    fi
    fail=1
  fi
  rm -f "$check_err"
fi

# A performance sample artifact, when present, must satisfy the benchmark
# contract. When the project declares a budget and the UX gate passed (the
# diff touched a UI/data/navigation surface), the artifact is required.
perf_artifact="$dir/evidence/perf-sample.json"
perf_budget="$(sdlc_manifest_get ".quality.performance" "" 2>/dev/null || true)"
if [ -f "$perf_artifact" ]; then
  if ! bash "$root/.agents/pipeline/scripts/check-perf-sample.sh" "$perf_artifact"; then
    echo "handoff: evidence/perf-sample.json violates the performance sample contract" >&2
    fail=1
  fi
elif [ -n "$perf_budget" ] && [ "$perf_budget" != "null" ] && [ "$(jq -r '.ux.status // empty' "$gates" 2>/dev/null || true)" = "pass" ]; then
  echo "handoff: the project declares quality.performance and the ux gate passed, but evidence/perf-sample.json is missing (noise rule / median-of-5 artifact)" >&2
  fail=1
fi

if ! bash "$root/.agents/pipeline/scripts/verify-reviews.sh" "$issue" "$head"; then
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi

echo "handoff: ready at ${head:0:7}"
