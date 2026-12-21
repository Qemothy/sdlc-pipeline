#!/usr/bin/env bash
# Captures a green baseline once before launching a batch (orchestrator) or
# before slice 1 in a standalone run: runs the resolved unit command at HEAD
# and records the result in .agent/baseline.json (or .agent/<issue>/baseline.json
# when an issue id is passed). A red baseline is a pre-existing failure: the
# batch or run stops before any implementer can be blamed for it.
#
# Usage: baseline.sh [issue]
set -euo pipefail

issue="${1:-}"
case "$issue" in
  */* | *' '*) echo "baseline: invalid ticket id '$issue'" >&2; exit 2 ;;
esac
root="$(git rev-parse --show-toplevel)"
manifest="$root/.agents/sdlc.json"
[ -f "$manifest" ] || { echo "baseline: missing .agents/sdlc.json" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "baseline: jq is required" >&2; exit 2; }
# shellcheck source=lib.sh
source "$root/.agents/pipeline/scripts/lib.sh"
sdlc_env_source
unit="$(sdlc_command_run unit "")" || unit=""
[ -n "$unit" ] || { echo "baseline: commands.unit is not configured" >&2; exit 1; }
unit_id="$(sdlc_command_json unit 2>/dev/null | jq -r '.id // "unit"' 2>/dev/null || echo unit)"
needs_env="$(sdlc_command_needs_env unit)"
dev_mode="$(sdlc_config_get '.environment.dev.mode' 'none')"
preview_mode="$(sdlc_config_get '.environment.preview.mode' 'ephemeral')"
preview_avail="$(sdlc_config_get '.environment.preview.availableAt' 'draft-pr')"
if [ -n "$issue" ]; then
  dir="$root/.agent/$issue"
else
  dir="$root/.agent"
fi
mkdir -p "$dir/evidence"
head="$(git rev-parse HEAD)"
started="$(date -Iseconds)"
base_branch="$(sdlc_config_get '.baseBranch' 'main')"
base_ref="origin/$base_branch"
if git rev-parse --verify --quiet "${base_ref}^{commit}" >/dev/null 2>&1; then
  base_sha="$(git rev-parse "${base_ref}^{commit}")"
  if [ "$head" != "$base_sha" ]; then
    echo "baseline: HEAD ${head:0:7} is not the base $base_ref ${base_sha:0:7}; update the checkout to the base before capturing the baseline" >&2
    exit 1
  fi
fi
if [ "$needs_env" != "none" ] && [ "$dev_mode" = "none" ] && [ "$preview_mode" != "none" ]; then
  jq -n --arg head "$head" --arg cmd "$unit" --arg cid "$unit_id" --arg at "$started" \
    --arg reason "unit needsEnv=$needs_env; dev.mode=none and preview.mode=$preview_mode availableAt=$preview_avail" \
    '{head: $head, commandId: $cid, command: $cmd, exit: 0, at: $at, green: true, deferred: true, reason: $reason}' > "$dir/baseline.json"
  echo "baseline: deferred until $preview_mode preview at ${head:0:7}"
  exit 0
fi
set +e
log="$(cd "$root" && bash -c "$unit" 2>&1)"
code=$?
set -e
printf '%s\n' "$log" > "$dir/evidence/baseline.log"
jq -n --arg head "$head" --arg cmd "$unit" --arg cid "$unit_id" --argjson exit "$code" --arg at "$started" \
  '{head: $head, commandId: $cid, command: $cmd, exit: $exit, at: $at, green: ($exit == 0)}' > "$dir/baseline.json"
if [ "$code" -ne 0 ]; then
  echo "baseline: pre-existing failure at $head (unit command exited $code); fix on base branch before running tickets" >&2
  exit 1
fi
echo "baseline: green at ${head:0:7}"
