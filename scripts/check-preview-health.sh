#!/usr/bin/env bash
# Verifies the preview health identity through the environment adapter:
# wait-healthy must print non-sensitive JSON {env, head, seedMarker,
# providerModes}; env must be "preview" and head must match the local ticket
# head (or --expected-head).
#
# Usage: check-preview-health.sh <pr-number> [--expected-head <sha>]
set -euo pipefail
pr="${1:-}"
[ -n "$pr" ] || { echo "usage: check-preview-health.sh <pr-number> [--expected-head <sha>]" >&2; exit 2; }
shift
expected=""
while [ $# -gt 0 ]; do
  case "$1" in
    --expected-head) expected="${2:-}"; shift 2 ;;
    *) echo "check-preview-health: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
root="${SDLC_ROOT:-$(git rev-parse --show-toplevel)}"
sdlc="$root/.agents/pipeline/bin/sdlc"
[ -x "$sdlc" ] || { echo "check-preview-health: missing $sdlc" >&2; exit 2; }
export SDLC_ROOT="$root"
if [ -z "$expected" ]; then
  expected="$(git rev-parse HEAD 2>/dev/null || true)"
fi
url_json="$("$sdlc" environment url "$pr" --json)" || exit 2
url="$(printf '%s' "$url_json" | jq -r '.url // .base // empty')"
[ -n "$url" ] || { echo "check-preview-health: environment url returned no url/base" >&2; exit 2; }
set +e
health="$("$sdlc" environment wait-healthy "$url")"
code=$?
set -e
if [ "$code" -ne 0 ]; then
  echo "check-preview-health: wait-healthy failed (exit $code)" >&2
  exit 2
fi
if ! printf '%s' "$health" | jq -e 'type == "object"' >/dev/null 2>&1; then
  echo "check-preview-health: wait-healthy did not print JSON" >&2
  exit 1
fi
missing="$(printf '%s' "$health" | jq -r '["env","head","seedMarker","providerModes"] - keys | .[]' 2>/dev/null || true)"
if [ -n "$missing" ]; then
  echo "check-preview-health: health payload missing field(s): $(printf '%s' "$missing" | tr '\n' ' ')" >&2
  exit 1
fi
env_val="$(printf '%s' "$health" | jq -r '.env // empty')"
if [ "$env_val" != "preview" ]; then
  echo "check-preview-health: health env is '$env_val' (expected preview)" >&2
  exit 1
fi
head_val="$(printf '%s' "$health" | jq -r '.head // empty')"
if [ -n "$expected" ]; then
  if [ "$head_val" != "$expected" ] && [[ "$expected" != "$head_val"* ]] && [[ "$head_val" != "$expected"* ]]; then
    echo "check-preview-health: health head '$head_val' does not match expected '$expected'" >&2
    exit 1
  fi
fi
printf '%s\n' "$health" | jq -c .
