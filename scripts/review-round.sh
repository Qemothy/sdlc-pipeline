#!/usr/bin/env bash
# Records deterministic audit+review rounds and enforces the complexity budget.
#
# Round budget comes from .agent/<issue>/run.json .complexity via
# .gates.complexityRounds (simple=1, medium=2, complex=3; fallback
# .gates.reviewRounds). Round 1 is always `full`; rounds 2..N are automatic
# `fix-verify` rounds. Past N rounds no new round may open: final-round fixes
# are verified by check+test and stamped with `gate.sh <issue> review pass`.
#
# Each new round archives the previous round's reports under
# `reports/rounds/round-<n>/`. A technical `--retry <family>` after a stalled
# reviewer never spends a round.
#
# Usage:
#   review-round.sh start <issue> <head> [--retry <family>]
#   review-round.sh rebase <issue> <head> [--base <base>] --reason <text>
#   review-round.sh close <issue> <head> <pass|fail> [--blocking <family:id>=<paths>...] [--fixed-head <head>]
#   review-round.sh status <issue>
set -euo pipefail

usage() {
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

cmd="${1:-}"
[ -n "$cmd" ] || usage
shift

root="$(git rev-parse --show-toplevel)"
# shellcheck source=delta-classify.sh
source "$root/.agents/pipeline/scripts/delta-classify.sh"
# shellcheck source=lib.sh
source "$root/.agents/pipeline/scripts/lib.sh"
[ -n "${1:-}" ] || usage

issue="$1"
dir="$root/.agent/$issue"
[[ "$issue" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
  echo "review-round: invalid ticket id '$issue'" >&2
  exit 2
}
max_rounds="$(sdlc_round_budget "$issue")"
file="$dir/reviews.json"
reports_dir="$dir/reports"
mapfile -t families < <(sdlc_reviewer_names)
if [ "${#families[@]}" -eq 0 ]; then
  families=(glm haiku qwen)
fi
is_family() {
  local f
  for f in "${families[@]}"; do
    [ "$f" = "$1" ] && return 0
  done
  return 1
}

mkdir -p "$reports_dir"

if [ ! -f "$file" ]; then
  jq -n --arg issue "$issue" '{issue: $issue, rounds: []}' > "$file"
fi

write() {
  local tmp
  tmp="$(mktemp)"
  jq "$@" "$file" > "$tmp"
  mv "$tmp" "$file"
}

report_head() {
  local report="$1"
  [ -f "$report" ] || return 1
  local line
  line="$(grep -m1 -E '^\*\*Head:\*\*' "$report" || true)"
  [ -n "$line" ] || return 1
  line="${line#\*\*Head:\*\*}"
  line="${line//\`/}"
  read -r line _ <<< "$line"
  git rev-parse --verify "${line}^{commit}" 2>/dev/null || return 1
}

report_round() {
  local report="$1"
  [ -f "$report" ] || return 1
  local line
  line="$(grep -m1 -E '^\*\*Round:\*\*' "$report" || true)"
  [ -n "$line" ] || return 1
  line="${line#\*\*Round:\*\*}"
  line="${line//\`/}"
  read -r line _ <<< "$line"
  printf '%s\n' "$line"
}

case "$cmd" in
start)
  head="${2:-}"
  [ -n "$head" ] || usage
  shift 2
  head="$(git rev-parse --verify "${head}^{commit}")"

  retry=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --retry)
      retry="${2:-}"
      [ -n "$retry" ] || {
        echo "review-round: --retry needs a family (${families[*]})" >&2
        exit 1
      }
      shift 2
      ;;
    *)
      echo "review-round: unknown argument '$1'" >&2
      exit 1
      ;;
    esac
  done

  if [ -n "$retry" ] && ! is_family "$retry"; then
    echo "review-round: unknown reviewer family '$retry' (${families[*]})" >&2
    exit 1
  fi

  round="$(jq -r --arg head "$head" '[.rounds[] | select(.head == $head)] | last | .round // empty' "$file")"

  if [ -n "$retry" ] && [ -z "$round" ]; then
    echo "review-round: --retry needs an existing round at ${head:0:7}; start a new round without it" >&2
    exit 1
  fi

  rebased_round="$(jq -r --arg head "$head" '[.rounds[] | select((.rebasedTo // empty) == $head)] | last | .round // empty' "$file")"
  if [ -z "$round" ] && [ -n "$rebased_round" ]; then
    echo "review-round: head ${head:0:7} was already certified in round $rebased_round (rebased)" >&2
    echo "  a new opinion requires a source change" >&2
    exit 1
  fi

  if [ -n "$round" ]; then
    status="$(jq -r --argjson r "$round" '.rounds[] | select(.round == $r) | .status' "$file")"
    report="$reports_dir/review-$retry.md"

    if [ -n "$retry" ]; then
      seen_head="$(report_head "$report" || true)"
      seen_round="$(report_round "$report" || true)"
      if [ "$seen_head" = "$head" ] && [ "$seen_round" = "$round" ]; then
        echo "review-round: reviewer $retry already certifies round $round at ${head:0:7}; a new opinion requires a new head" >&2
        exit 1
      fi
      write --argjson r "$round" --arg family "$retry" --arg at "$(date -Iseconds)" '
        .rounds = [.rounds[] | if .round == $r then
          .retries = ((.retries // []) + [{family: $family, startedAt: $at, status: "open"}])
        else . end]
      '
      echo "review-round: retry round $round at ${head:0:7} for $retry"
      echo "  write .agent/$issue/reports/review-$retry.md with **Round:** $round"
      exit 0
    fi

    case "$status" in
    open)
      echo "review-round: round $round is already open at ${head:0:7}" >&2
      echo "  dispatch only a missing family with: review-round.sh start $issue $head --retry <family>" >&2
      ;;
    pass)
      echo "review-round: head ${head:0:7} was already certified in round $round" >&2
      echo "  a new opinion requires a new head (fix, then dispatch round $((round + 1)))" >&2
      ;;
    *)
      echo "review-round: round $round at ${head:0:7} is closed ($status)" >&2
      echo "  a new opinion requires a new head" >&2
      ;;
    esac
    exit 1
  fi

  next="$(jq -r '([.rounds[].round] | max // 0) + 1' "$file")"
  last_status="$(jq -r '.rounds[-1].status // empty' "$file")"
  last_effective="$(jq -r '.rounds[-1] | (.rebasedTo // .head // empty)' "$file")"

  if [ "$last_status" = "pass" ] && [ -n "$last_effective" ] && [ "$last_effective" != "$head" ]; then
    if git merge-base --is-ancestor "$last_effective" "$head" 2>/dev/null; then
      delta="$(delta_kind "$last_effective" "$head")"
      case "$delta" in
      docs-only | test-only | none)
        echo "review-round: head moved by a $delta delta; no new review round is needed" >&2
        echo "  verify-reviews.sh accepts the delta at ${head:0:7}" >&2
        exit 1
        ;;
      esac
    fi
  fi

  if [ "$next" -gt "$max_rounds" ]; then
    echo "review-round: round budget ($max_rounds) exhausted; apply final-round fixes, pass check+test, and stamp review pass" >&2
    exit 1
  fi

  kind="full"
  [ "$next" -ge 2 ] && kind="fix-verify"

  # Keep the previous round's reports before this round's dispatch overwrites
  # the same paths. Copies, so the current paths still hold the latest round.
  prev=$((next - 1))
  if [ "$prev" -ge 1 ] && compgen -G "$reports_dir/review-*.md" >/dev/null; then
    archive="$reports_dir/rounds/round-$prev"
    mkdir -p "$archive"
    cp -p "$reports_dir"/review-*.md "$archive/"
    [ -f "$reports_dir/review.md" ] && cp -p "$reports_dir/review.md" "$archive/"
    echo "review-round: kept round $prev reports in reports/rounds/round-$prev/" >&2
  fi

  base="$(jq -r '.head // empty' "$dir/predecessor.json" 2>/dev/null || true)"
  [ -n "$base" ] || base="$(git merge-base "$(sdlc_base_ref)" "$head" 2>/dev/null || true)"

  superseded="$(jq -r '[.rounds[] | select(.status == "open")] | length' "$file")"
  if [ "$superseded" -gt 0 ]; then
    write --arg at "$(date -Iseconds)" '
      .rounds = [.rounds[] | if .status == "open" then
        .status = "superseded" | .supersededAt = $at
      else . end]
    '
    echo "review-round: superseded $superseded open round(s) at an older head" >&2
  fi

  reports_json="$(printf '%s\n' "${families[@]}" | jq -R -s 'split("\n") | map(select(length > 0)) | map({key: ., value: ("reports/review-" + . + ".md")}) | from_entries')"
  write --argjson n "$next" --arg head "$head" --arg base "$base" --arg at "$(date -Iseconds)" --arg kind "$kind" --argjson reports "$reports_json" '
    .rounds += [{
      round: $n,
      kind: $kind,
      head: $head,
      base: $base,
      startedAt: $at,
      status: "open",
      reports: $reports,
      retries: []
    }]
  '

  echo "review-round: round $next/$max_rounds ($kind) at ${head:0:7}"
  echo "  dispatch exactly one subagent per family, all configured families concurrently"
  echo "  write .agent/$issue/reports/review-<family>.md with **Round:** $next and **Head:** $head"
  ;;

rebase)
  head="${2:-}"
  [ -n "$head" ] || usage
  shift 2
  new_base=""
  reason=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --base)
      new_base="${2:-}"
      [ -n "$new_base" ] || {
        echo "review-round: --base needs a commit" >&2
        exit 1
      }
      shift 2
      ;;
    --reason)
      reason="${2:-}"
      [ -n "$reason" ] || {
        echo "review-round: --reason needs text" >&2
        exit 1
      }
      shift 2
      ;;
    *)
      echo "review-round: unknown argument '$1'" >&2
      exit 1
      ;;
    esac
  done

  [ -n "$reason" ] || {
    echo "review-round: rebase needs --reason (the equivalence record)" >&2
    exit 1
  }
  head="$(git rev-parse --verify "${head}^{commit}" 2>/dev/null)" || {
    echo "review-round: rebase head is not a commit" >&2
    exit 1
  }
  [ -f "$file" ] || {
    echo "review-round: no review round recorded" >&2
    exit 1
  }
  round="$(jq -r '[.rounds[]] | last | .round // empty' "$file")"
  [ -n "$round" ] || {
    echo "review-round: no review round recorded" >&2
    exit 1
  }
  round_json="$(jq -c --argjson r "$round" '.rounds[] | select(.round == $r)' "$file")"
  status="$(jq -r '.status' <<< "$round_json")"
  if [ "$status" != "pass" ]; then
    echo "review-round: rebase can only carry a pass round (round $round is $status)" >&2
    exit 1
  fi
  old_head="$(jq -r '.head' <<< "$round_json")"
  old_effective="$(jq -r '.rebasedTo // .fixedHead // .head' <<< "$round_json")"
  old_base="$(jq -r '.base // empty' <<< "$round_json")"
  if [ -z "$old_base" ]; then
    echo "review-round: round $round has no base to compare the rebase against" >&2
    exit 1
  fi
  if [ -z "$new_base" ]; then
    new_base="$(jq -r '.head // empty' "$dir/predecessor.json" 2>/dev/null || true)"
  fi
  if [ -z "$new_base" ]; then
    new_base="$(git merge-base "$(sdlc_base_ref)" "$head" 2>/dev/null || true)"
  fi
  new_base="$(git rev-parse --verify "${new_base}^{commit}" 2>/dev/null)" || {
    echo "review-round: cannot resolve the new base for ${head:0:7}" >&2
    exit 1
  }
  if ! git merge-base --is-ancestor "$new_base" "$head"; then
    echo "review-round: new base ${new_base:0:7} is not an ancestor of ${head:0:7}" >&2
    exit 1
  fi
  if [ "$head" = "$old_effective" ]; then
    echo "review-round: ${head:0:7} is already the reviewed head" >&2
    exit 1
  fi

  tmp="$(mktemp)"
  if ! git merge-tree --write-tree --merge-base="$old_base" "$new_base" "$old_effective" >"$tmp" 2>/dev/null; then
    rm -f "$tmp"
    echo "review-round: rebase produces a source conflict; source changed, so open a new review round" >&2
    exit 1
  fi
  merged_tree="$(head -n1 "$tmp")"
  rm -f "$tmp"
  if [ -z "$merged_tree" ]; then
    echo "review-round: could not compute the clean rebase tree" >&2
    exit 1
  fi
  rebase_delta="$(delta_kind "$merged_tree" "$head")"
  if [ "$rebase_delta" = "source" ]; then
    changed="$(source_delta_paths "$merged_tree" "$head")"
    printf 'review-round: rebase changed source beyond the clean merge:\n%s\n' "$changed" >&2
    echo "  open a new review round for a source change" >&2
    exit 1
  fi

  write --argjson r "$round" --arg to "$head" --arg base "$new_base" --arg from "$old_effective" --arg at "$(date -Iseconds)" --arg reason "$reason" '
    .rounds = [.rounds[] | if .round == $r then
      .rebasedTo = $to
      | .rebasedAt = $at
      | .rebasedReason = $reason
      | .base = $base
      | .rebases = ((.rebases // []) + [{from: $from, to: $to, base: $base, reason: $reason, at: $at}])
    else . end]
  '
  echo "review-round: round $round carried across rebase: ${old_effective:0:7} -> ${head:0:7}"
  echo "  source diff matches the clean merge; only ${rebase_delta} changed at the new head"
  echo "  reports still name ${old_head:0:7}; verify-reviews.sh accepts the rebased head"
  ;;

close)
  head="${2:-}"
  status="${3:-}"
  [ -n "$head" ] && [ -n "$status" ] || usage
  case "$status" in
  pass | fail) ;;
  *)
    echo "review-round: close needs pass|fail, got '$status'" >&2
    exit 1
    ;;
  esac
  shift 3
  blocking=()
  fixed_head=""
  while [ $# -gt 0 ]; do
    case "$1" in
    --blocking)
      [ -n "${2:-}" ] || {
        echo "review-round: --blocking needs <family:id>=<paths>" >&2
        exit 1
      }
      blocking+=("$2")
      shift 2
      ;;
    --fixed-head)
      [ -n "${2:-}" ] || {
        echo "review-round: --fixed-head needs a commit" >&2
        exit 1
      }
      fixed_head="$(git rev-parse --verify "${2}^{commit}")"
      shift 2
      ;;
    *)
      echo "review-round: unknown argument '$1'" >&2
      exit 1
      ;;
    esac
  done
  head="$(git rev-parse --verify "${head}^{commit}")"
  round="$(jq -r --arg head "$head" '[.rounds[] | select(.head == $head)] | last | .round // empty' "$file")"
  if [ -z "$round" ]; then
    echo "review-round: no round at ${head:0:7}; nothing to close" >&2
    exit 1
  fi

  blocking_json="null"
  if [ "${#blocking[@]}" -gt 0 ]; then
    if [ "$status" != "fail" ]; then
      echo "review-round: --blocking records the findings of a failed round; '$status' has none" >&2
      exit 1
    fi
    blocking_json="[]"
    for entry in "${blocking[@]}"; do
      id="${entry%%=*}"
      paths="${entry#*=}"
      if [ "$id" = "$entry" ] || [ -z "$paths" ]; then
        echo "review-round: --blocking needs <family:id>=<paths>, got '$entry'" >&2
        exit 1
      fi
      fam="${id%%:*}"
      rest="${id#*:}"
      if [ "$fam" = "$id" ] || [ -z "$rest" ] || ! is_family "$fam" || ! [[ "$rest" =~ ^[A-Za-z0-9._-]+$ ]]; then
        echo "review-round: blocking id must be <family:id> with family in (${families[*]}), got '$id'" >&2
        exit 1
      fi
      IFS=',' read -r -a path_list <<< "$paths"
      files_json="$(printf '%s\n' "${path_list[@]}" | jq -R . | jq -s '.')"
      blocking_json="$(jq --arg id "$id" --argjson files "$files_json" '. + [{id: $id, files: $files}]' <<< "$blocking_json")"
    done
  fi

  write --argjson r "$round" --arg status "$status" --arg at "$(date -Iseconds)" --argjson blocking "$blocking_json" --arg fixed_head "$fixed_head" '
    .rounds = [.rounds[] | if .round == $r then
      .status = $status
      | .closedAt = $at
      | .retries = ((.retries // []) | map(.status = $status))
      | (if $blocking != null then .blocking = $blocking else . end)
      | (if $fixed_head != "" then .fixedHead = $fixed_head else . end)
    else . end]
  '
  echo "review-round: round $round at ${head:0:7} closed $status${fixed_head:+ (fixed at ${fixed_head:0:7})}"
  ;;

status)
  jq -r --argjson max "$max_rounds" '.rounds[] | "round \(.round)/\($max)\t\(.kind // "full")\t\(.head[0:7])\t\(.status)\t\(.startedAt)"' "$file"
  ;;

*)
  usage
  ;;
esac
