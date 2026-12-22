#!/usr/bin/env bash
# Verifies the review gate: at least .models.minReviewers configured families
# report at the same reviewed head and round, and any later commit in the delta
# touching no source code (docs, evidence, tests, and test config are allowed).
# A round carried across a clean rebase records its new head as rebasedTo.
#
# Usage: verify-reviews.sh <issue> <head>
set -euo pipefail

issue="${1:?usage: verify-reviews.sh <issue> <head>}"
head="${2:?usage: verify-reviews.sh <issue> <head>}"

root="$(git rev-parse --show-toplevel)"
# shellcheck source=../../scripts/delta-classify.sh
source "$root/.agents/pipeline/scripts/delta-classify.sh"
source "$root/.agents/pipeline/scripts/lib.sh"
mapfile -t families < <(sdlc_reviewer_names)
if [ "${#families[@]}" -eq 0 ]; then
  families=(glm haiku qwen)
fi
min_reviewers="$(sdlc_config_get ".models.minReviewers" "${#families[@]}" 2>/dev/null || echo "${#families[@]}")"
if ! [[ "$min_reviewers" =~ ^[0-9]+$ ]] || [ "$min_reviewers" -lt 1 ]; then
  min_reviewers="${#families[@]}"
fi
if [ "$min_reviewers" -gt "${#families[@]}" ]; then
  min_reviewers="${#families[@]}"
fi
missing_families=()
base_dir="$root/.agent/$issue"
dir="$base_dir/reports"
ledger="$base_dir/reviews.json"
fail=0
heads=()

if [ ! -f "$ledger" ]; then
  echo "review-gate: missing .agent/$issue/reviews.json" >&2
  echo "review-gate: run .agents/pipeline/scripts/review-round.sh start $issue <head> before dispatching reviewers" >&2
  exit 1
fi

round_json="$(jq -c '[.rounds[]] | last // empty' "$ledger")"
if [ -z "$round_json" ]; then
  echo "review-gate: no review round recorded; run review-round.sh start $issue <head>" >&2
  exit 1
fi

round="$(jq -r '.round' <<< "$round_json")"
round_status="$(jq -r '.status' <<< "$round_json")"
reviewed="$(jq -r '.head' <<< "$round_json")"
reviewed_short="${reviewed:0:7}"
fixed_head="$(jq -r '.fixedHead // empty' <<< "$round_json")"
effective_reviewed="$(jq -r '.rebasedTo // .head' <<< "$round_json")"
max_rounds="$(sdlc_round_budget "$issue")"

if [ "$round" -gt "$max_rounds" ]; then
  echo "review-gate: round $round exceeds complexity round budget ($max_rounds)" >&2
  exit 1
fi

is_final_round_fix=0
delta_kind_after=""
final_fix_gate_head="$head"
fixed_head_valid=0

# A certified final-round fix is frozen at fixedHead: only a non-source delta
# may follow it. Before that certification, an open/failed final round may fix
# findings at a new head once check+test pass there (verified below).
if [ -n "$fixed_head" ] && [ "$round" -eq "$max_rounds" ]; then
  if [ "$fixed_head" = "$head" ]; then
    fixed_head_valid=1
  elif git merge-base --is-ancestor "$fixed_head" "$head" 2>/dev/null; then
    fixed_delta="$(delta_kind "$fixed_head" "$head")"
    case "$fixed_delta" in
      docs-only | test-only | none)
        fixed_head_valid=1
        final_fix_gate_head="$fixed_head"
        ;;
    esac
  fi
fi

if [ "$effective_reviewed" != "$head" ]; then
  if git merge-base --is-ancestor "$effective_reviewed" "$head" 2>/dev/null; then
    delta_kind_after="$(delta_kind "$effective_reviewed" "$head")"
    if [ "$fixed_head_valid" -eq 1 ]; then
      is_final_round_fix=1
    elif [ -z "$fixed_head" ] && [ "$delta_kind_after" = "source" ] \
      && [ "$round" -eq "$max_rounds" ] && [ "$round_status" != "pass" ]; then
      # Final-round batch fixes answer an open/failed round; a source delta
      # after a clean pass has no findings to fix and no round N+1 to reopen.
      is_final_round_fix=1
    fi
  fi
fi

case "$round_status" in
open | pass) ;;
fail)
  if [ "$is_final_round_fix" -ne 1 ]; then
    echo "review-gate: round $round at $reviewed_short is $round_status, not pass" >&2
    exit 1
  fi
  ;;
superseded)
  echo "review-gate: round $round at $reviewed_short was superseded by a later round" >&2
  exit 1
  ;;
*)
  echo "review-gate: round $round at $reviewed_short is $round_status, not pass" >&2
  exit 1
  ;;
esac

# Optional arbiter triage report: when present and certifying this round and
# head with **Verdict:** pass and an empty Action list (FIX), reviewer-level
# fails on rejected noise are overridden instead of deadlocking the gate.
# On the final round (round == max_rounds), **Verdict:** fix is also accepted
# once final-round fixes pass check + test at HEAD.
arbiter_pass=0
triage="$dir/review-triage.md"
if [ -f "$triage" ]; then
  triage_round="$(grep -m1 -E '^\*\*Round:\*\*' "$triage" || true)"
  triage_round="${triage_round#\*\*Round:\*\*}"
  triage_round="${triage_round//\`/}"
  read -r triage_round _ <<< "$triage_round"
  if [ "$triage_round" != "$round" ]; then
    echo "review-gate: reports/review-triage.md is not round $round (says '${triage_round:-none}')" >&2
    fail=1
  fi

  triage_head_line="$(grep -m1 -E '^\*\*Head:\*\*' "$triage" || true)"
  if [ -z "$triage_head_line" ]; then
    echo "review-gate: reports/review-triage.md has no **Head:** line" >&2
    fail=1
  else
    triage_head="${triage_head_line#\*\*Head:\*\*}"
    triage_head="${triage_head//\`/}"
    read -r triage_head _ <<< "$triage_head"
    if ! git rev-parse --verify --quiet "${triage_head}^{commit}" > /dev/null; then
      echo "review-gate: reports/review-triage.md head '$triage_head' is not a commit" >&2
      fail=1
    elif [ "$(git rev-parse "${triage_head}^{commit}")" != "$reviewed" ]; then
      echo "review-gate: reports/review-triage.md head does not match reviewed head ($reviewed_short)" >&2
      fail=1
    fi
  fi

  if grep -qE "\*\*Verdict:\*\* *pass" "$triage"; then
    fix_rows="$(awk '
      /^## Action list \(FIX\)/ { in_sec=1; next }
      /^## / { in_sec=0 }
      in_sec && /^\|/ {
        if ($0 ~ /^\|[ \t]*#/ || $0 ~ /^\|[ \t:-]+\|/) next
        stripped = $0
        gsub(/[| \t—–-]/, "", stripped)
        if (stripped != "") count++
      }
      END { print count + 0 }
    ' "$triage")"
    if [ "$fix_rows" -gt 0 ]; then
      echo "review-gate: reports/review-triage.md says pass but still lists $fix_rows item(s) in Action list (FIX)" >&2
      fail=1
    elif [ "$fail" -eq 0 ]; then
      arbiter_pass=1
    fi
  elif grep -qE "\*\*Verdict:\*\* *fix" "$triage"; then
    if [ "$is_final_round_fix" -eq 1 ]; then
      arbiter_pass=1
    else
      echo "review-gate: reports/review-triage.md says fix" >&2
      fail=1
    fi
  else
    echo "review-gate: reports/review-triage.md has no **Verdict:** pass|fix" >&2
    fail=1
  fi
fi

for family in "${families[@]}"; do
  report_rel="$(jq -r --arg family "$family" '.reports[$family] // empty' <<< "$round_json")"
  if [ -z "$report_rel" ]; then
    missing_families+=("$family (no report path)")
    continue
  fi
  report="$base_dir/$report_rel"
  if [ ! -f "$report" ]; then
    missing_families+=("$family (missing .agent/$issue/$report_rel)")
    continue
  fi

  reported_round="$(grep -m1 -E '^\*\*Round:\*\*' "$report" || true)"
  reported_round="${reported_round#\*\*Round:\*\*}"
  reported_round="${reported_round//\`/}"
  read -r reported_round _ <<< "$reported_round"
  if [ "$reported_round" != "$round" ]; then
    echo "review-gate: .agent/$issue/$report_rel is not round $round (says '${reported_round:-none}')" >&2
    fail=1
  fi

  if grep -qE "\*\*Status:\*\* *fail" "$report"; then
    if [ "$is_final_round_fix" -eq 1 ]; then
      echo "review-gate: $report_rel says fail (accepted: final-round fix)"
    elif [ "$arbiter_pass" -eq 1 ]; then
      echo "review-gate: $report_rel says fail (overridden by review-triage.md pass)"
    else
      echo "review-gate: $report_rel says fail" >&2
      fail=1
    fi
  elif ! grep -qE "\*\*Status:\*\* *pass" "$report"; then
    echo "review-gate: $report_rel has no **Status:** pass" >&2
    fail=1
  fi

  # Every blocking finding must carry a repro: a one-line command or exact
  # code path a human can re-run. A blocking finding without a repro is an
  # opinion and cannot be verified. Skipped when review-triage.md already
  # overrode the family's fail with **Verdict:** pass.
  if [ "$arbiter_pass" -ne 1 ]; then
    no_repro="$(awk -F'|' '
      /^\|/ {
        sev = $4; repro = $8
        gsub(/^[ \t]+|[ \t]+$/, "", sev)
        gsub(/^[ \t]+|[ \t]+$/, "", repro)
        if (sev == "blocking" && (repro == "" || repro == "-" || repro == "—" || tolower(repro) == "none")) {
          print NR ": missing Repro"
        }
      }
    ' "$report" || true)"
    if [ -n "$no_repro" ]; then
      echo "review-gate: $report_rel has blocking finding(s) without a Repro command:" >&2
      printf '%s\n' "$no_repro" >&2
      fail=1
    fi
  fi

  # A pass report certifies the head, so it cannot still carry a blocking
  # finding: a fixed or withdrawn finding is removed, not left in the table.
  blocking_rows="$(awk -F'|' '
    /^\|/ {
      sev = $4
      gsub(/^[ \t]+|[ \t]+$/, "", sev)
      if (sev == "blocking") count++
    }
    END { print count + 0 }
  ' "$report")"
  if grep -qE "\*\*Status:\*\* *pass" "$report" && [ "$blocking_rows" -gt 0 ]; then
    echo "review-gate: $report_rel says pass but still lists $blocking_rows blocking finding(s)" >&2
    fail=1
  fi

  line="$(grep -m1 -E '^\*\*Head:\*\*' "$report" || true)"
  if [ -z "$line" ]; then
    echo "review-gate: $report_rel has no **Head:** line" >&2
    fail=1
    continue
  fi

  reported="${line#\*\*Head:\*\*}"
  reported="${reported//\`/}"
  read -r reported _ <<< "$reported"
  if ! git rev-parse --verify --quiet "${reported}^{commit}" > /dev/null; then
    echo "review-gate: $report_rel head '$reported' is not a commit" >&2
    fail=1
    continue
  fi
  heads+=("$(git rev-parse "${reported}^{commit}")")
done

if [ "${#heads[@]}" -lt "$min_reviewers" ]; then
  echo "review-gate: only ${#heads[@]} of $min_reviewers required reviewer family report(s) valid" >&2
  for m in "${missing_families[@]}"; do
    echo "review-gate: missing $m" >&2
  done
  exit 1
fi
if [ "${#missing_families[@]}" -gt 0 ]; then
  echo "review-gate: proceeding with ${#heads[@]} of ${#families[@]} configured families (minReviewers=$min_reviewers); missing:" >&2
  for m in "${missing_families[@]}"; do
    echo "review-gate: missing $m" >&2
  done
fi

for reported_head in "${heads[@]}"; do
  if [ "$reported_head" != "$reviewed" ]; then
    echo "review-gate: families reviewed different heads ($reviewed vs $reported_head)" >&2
    fail=1
  fi
done

aggregate="$dir/review.md"
if [ ! -f "$aggregate" ]; then
  echo "review-gate: missing reports/review.md" >&2
  fail=1
elif ! grep -q "$reviewed_short" "$aggregate"; then
  echo "review-gate: review.md does not name the reviewed head $reviewed_short" >&2
  fail=1
fi

if [ "$effective_reviewed" != "$head" ]; then
  if ! git merge-base --is-ancestor "$effective_reviewed" "$head"; then
    echo "review-gate: reviewed head ${effective_reviewed:0:7} is not an ancestor of ${head:0:7}" >&2
    fail=1
  elif [ "$delta_kind_after" = "source" ]; then
    if [ "$is_final_round_fix" -eq 1 ]; then
      gates_file="$dir/gates.json"
      for req_gate in check test; do
        g_status="$(jq -r --arg g "$req_gate" '.[$g].status // empty' "$gates_file" 2>/dev/null || true)"
        g_head="$(jq -r --arg g "$req_gate" '.[$g].head // empty' "$gates_file" 2>/dev/null || true)"
        g_ok=0
        if [ "$g_status" = "pass" ] && [ -n "$g_head" ]; then
          if [ "$g_head" = "$final_fix_gate_head" ]; then
            g_ok=1
          elif git merge-base --is-ancestor "$g_head" "$final_fix_gate_head" 2>/dev/null; then
            g_delta="$(delta_kind "$g_head" "$final_fix_gate_head")"
            [ "$g_delta" = "docs-only" ] && g_ok=1
          fi
        fi
        if [ "$g_ok" -ne 1 ]; then
          echo "review-gate: final-round fixes at ${head:0:7} require passing $req_gate gate at ${final_fix_gate_head:0:7}" >&2
          fail=1
        fi
      done
    else
      code="$(source_delta_paths "$effective_reviewed" "$head")"
      printf 'review-gate: source changed after the reviewed head %s:\n%s\n' "$reviewed_short" "$code" >&2
      fail=1
    fi
  fi
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi

if [ "$reviewed" = "$head" ]; then
  echo "review-gate: round $round/$max_rounds, ${#families[@]} families at $reviewed_short"
elif [ "$is_final_round_fix" -eq 1 ]; then
  echo "review-gate: round $round/$max_rounds, ${#families[@]} families at $reviewed_short (final-round fix verified by check+test at ${head:0:7})"
elif [ "$effective_reviewed" != "$reviewed" ] && [ "$effective_reviewed" = "$head" ]; then
  echo "review-gate: round $round/$max_rounds, ${#families[@]} families at $reviewed_short (rebased to ${head:0:7})"
elif [ "$effective_reviewed" != "$reviewed" ]; then
  echo "review-gate: round $round/$max_rounds, ${#families[@]} families at $reviewed_short (rebased to ${effective_reviewed:0:7}; ${delta_kind_after} delta to ${head:0:7})"
else
  echo "review-gate: round $round/$max_rounds, ${#families[@]} families at $reviewed_short (${delta_kind_after} delta to ${head:0:7})"
fi
