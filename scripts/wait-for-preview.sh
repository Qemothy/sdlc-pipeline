#!/usr/bin/env bash
# Waits for the preview contract on a PR, then prints the preview URL.
# Uses the ci adapter for check states and the environment adapter for the URL.
#
# Usage: wait-for-preview.sh <pr-number> [timeout-seconds]
#
# Environment:
#   PREVIEW_INTERVAL_SECONDS  poll interval, default 15
#   PREVIEW_MISSING_POLLS     polls to allow a dependent check to register,
#                             default 2 (a missing check is then a failure)
set -euo pipefail

pr="${1:?usage: wait-for-preview.sh <pr> [timeout]}"
timeout="${2:-900}"
interval="${PREVIEW_INTERVAL_SECONDS:-15}"
missing_limit="${PREVIEW_MISSING_POLLS:-2}"
elapsed=0
missing=0

if ! [[ "$pr" =~ ^[1-9][0-9]*$ ]]; then
  echo "preview: pr must be a positive integer (got '$pr')" >&2
  exit 2
fi
if ! [[ "$timeout" =~ ^[0-9]+$ ]]; then
  echo "preview: timeout must be a non-negative integer (got '$timeout')" >&2
  exit 2
fi
if ! [[ "$interval" =~ ^[0-9]+$ ]]; then
  echo "preview: PREVIEW_INTERVAL_SECONDS must be a non-negative integer (got '$interval')" >&2
  exit 2
fi
if ! [[ "$missing_limit" =~ ^[1-9][0-9]*$ ]]; then
  echo "preview: PREVIEW_MISSING_POLLS must be a positive integer (got '$missing_limit')" >&2
  exit 2
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "preview: jq is required" >&2
  exit 2
fi

root="${SDLC_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
sdlc="$root/.agents/pipeline/bin/sdlc"
if [ ! -x "$sdlc" ]; then
  echo "preview: dispatcher not found at $sdlc" >&2
  exit 2
fi
export SDLC_ROOT="$root"

resolved_config="$(SDLC_ROOT="$root" "$sdlc" config resolve)"
required_raw="$(printf '%s' "$resolved_config" | jq -c '.environment.checks // ["preview/deploy","preview/seed","preview/e2e"]')"
if ! printf '%s' "$required_raw" | jq -e 'type == "array" and length > 0' >/dev/null 2>&1; then
  echo "preview: .environment.checks must be a non-empty JSON array" >&2
  exit 2
fi
mapfile -t required < <(printf '%s' "$required_raw" | jq -r '.[]')
docs_only_check="$(printf '%s' "$resolved_config" | jq -r '.environment.docsOnlyCheck // "preview/docs-only"')"
expected_head="$(git rev-parse HEAD 2>/dev/null || true)"

json='{"checks":[]}'

check_name_for() {
  printf '%s' "$resolved_config" | jq -r --arg n "$1" '.environment.checkMap[$n] // $n'
}

state_of() {
  local logical="$1" actual
  actual="$(check_name_for "$logical")"
  printf '%s' "$json" | jq -r --arg name "$actual" --arg expected "$expected_head" '
    [.checks[] | select(.name == $name)] as $found
    | if ($found | length) == 0 then ""
      else
        ($found[0].head // "") as $h
        | if ($h != "") and ($expected != "") and ($h != $expected)
             and (($expected | startswith($h)) | not)
             and (($h | startswith($expected)) | not)
          then "stale"
          else (($found[0].state // "") | ascii_downcase) end
      end
  '
}

fetch_checks() {
  local err detail code raw
  err="$(mktemp)"
  set +e
  raw="$("$sdlc" ci checks "$pr" --json 2>"$err")"
  code=$?
  set -e
  detail="$(tr '\n' ' ' < "$err" | sed -E 's/  +/ /g' || true)"
  rm -f "$err"
  detail="${detail% }"

  if [ "$code" -ne 0 ]; then
    echo "preview: ci checks failed for PR #$pr${detail:+: $detail}" >&2
    exit 2
  fi
  if [ -z "$raw" ]; then
    json='{"checks":[]}'
  elif printf '%s' "$raw" | jq -e '.checks | type == "array"' >/dev/null 2>&1; then
    json="$raw"
  else
    echo "preview: ci checks returned invalid payload for PR #$pr${detail:+: $detail}" >&2
    exit 2
  fi
}

is_pending() {
  case "$1" in
    "" | pending | queued | in_progress | in-progress | expected | waiting | requested) return 0 ;;
    *) return 1 ;;
  esac
}

is_green() { [ "$1" = "success" ]; }
upper() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]'; }

while [ "$elapsed" -lt "$timeout" ]; do
  fetch_checks

  states=()
  any_skipped=0
  all_skipped=1
  all_success=1
  bad=""
  missing_required=0
  missing_names=""
  for name in "${required[@]}"; do
    st="$(state_of "$name")"
    states+=("$st")
    [ "$st" = "skipped" ] && any_skipped=1 || all_skipped=0
    [ "$st" = "success" ] || all_success=0
    if [ -z "$st" ]; then
      missing_required=1
      missing_names+="$name "
    elif [ "$st" = "skipped" ]; then
      :
    elif ! is_pending "$st" && ! is_green "$st"; then
      bad+="$name: $(upper "$st")"$'\n'
    fi
  done

  if [ "$any_skipped" -eq 1 ]; then
    docs_state="$(state_of "$docs_only_check")"
    if [ "$docs_state" = "success" ]; then
      if [ "$all_skipped" -eq 1 ]; then
        echo "preview: docs-only change; preview checks skipped (no preview deployed)"
        exit 0
      fi
      if [ -n "$bad" ]; then
        echo "preview: a check is not green on a docs-only PR" >&2
        printf '%s' "$bad" >&2
        exit 1
      fi
      if [ "$missing_required" -eq 1 ]; then
        missing=$((missing + 1))
        if [ "$missing" -ge "$missing_limit" ]; then
          echo "preview: docs-only preview checks are incomplete (missing: ${missing_names%% }); a missing check is a failure" >&2
          exit 1
        fi
      else
        missing=0
      fi
      sleep "$interval"
      elapsed=$((elapsed + interval))
      continue
    fi
    case "$docs_state" in
      "" | pending | queued | in_progress | in-progress | expected | waiting | requested)
        missing=$((missing + 1))
        if [ "$docs_state" = "" ] && [ "$missing" -ge "$missing_limit" ]; then
          echo "preview: $docs_only_check is missing while a preview check is SKIPPED; a source push cannot skip the preview" >&2
          exit 1
        fi
        sleep "$interval"
        elapsed=$((elapsed + interval))
        continue
        ;;
      *)
        echo "preview: a preview check is SKIPPED but $docs_only_check is '$(upper "$docs_state")'" >&2
        exit 1
        ;;
    esac
  fi

  if [ -n "$bad" ]; then
    echo "preview: a check is not green" >&2
    printf '%s' "$bad" >&2
    printf '%s\n' "$json" | jq -r '
      .checks[]
      | select((.state | ascii_downcase) != "success" and (.state | ascii_downcase) != "pending")
      | "\(.name): \(.state) \(.link // "")"
    ' >&2 || true
    exit 1
  fi

  if [ "$all_success" -eq 1 ]; then
    url_json="$("$sdlc" environment url "$pr" --json 2>/dev/null || true)"
    url="$(printf '%s' "$url_json" | jq -r '.url // .base // empty' 2>/dev/null || true)"
    if [ -z "$url" ]; then
      echo "preview: checks are green but no preview URL was returned by the environment adapter for PR #$pr" >&2
      exit 2
    fi
    printf '%s\n' "$url"
    exit 0
  fi

  checks_len="$(printf '%s' "$json" | jq '.checks | length')"
  if [ "$checks_len" -gt 0 ]; then
    if [ "$missing_required" -eq 1 ]; then
      missing=$((missing + 1))
      if [ "$missing" -ge "$missing_limit" ]; then
        echo "preview: ${missing_names%% } is missing (required check(s): ${missing_names%% }); a missing required check is a failure" >&2
        exit 1
      fi
    else
      missing=0
    fi
  fi

  sleep "$interval"
  elapsed=$((elapsed + interval))
done

echo "preview: timed out after ${timeout}s" >&2
exit 2
