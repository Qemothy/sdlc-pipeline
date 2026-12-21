#!/usr/bin/env bash
# Runs a command and records reproducible evidence for the gate reports.
# Every entry names the head it ran on, the exact command, its command id and
# category when it maps to a manifest command, its exit code and both
# timestamps.
#
# Usage: evidence.sh <issue> <slug> [--category <cat>] [--command-id <id>] -- <command...>
#
# Writes .agent/<issue>/evidence/<slug>.log and appends one JSON line to
# .agent/<issue>/evidence/manifest.jsonl. Exits with the command's own status.
set -euo pipefail

issue="${1:?usage: evidence.sh <issue> <slug> [--category <cat>] [--command-id <id>] -- <command...>}"
slug="${2:?usage: evidence.sh <issue> <slug> [--category <cat>] [--command-id <id>] -- <command...>}"
shift 2

category=""
command_id=""
while [ $# -gt 0 ]; do
  case "$1" in
    --category)
      category="${2:-}"
      [ -n "$category" ] || { echo "evidence: --category needs a value" >&2; exit 1; }
      shift 2
      ;;
    --command-id)
      command_id="${2:-}"
      [ -n "$command_id" ] || { echo "evidence: --command-id needs a value" >&2; exit 1; }
      shift 2
      ;;
    --) shift; break ;;
    *)
      echo "evidence: expected -- before the command (got '$1')" >&2
      exit 1
      ;;
  esac
done
[ $# -gt 0 ] || {
  echo "evidence: missing command after --" >&2
  exit 1
}

root="$(git rev-parse --show-toplevel)"
# shellcheck source=lib.sh
source "$root/.agents/pipeline/scripts/lib.sh"
sdlc_env_source
dir="$root/.agent/$issue/evidence"
mkdir -p "$dir"
log="$dir/$slug.log"
manifest="$dir/manifest.jsonl"
head="$(git rev-parse HEAD)"
started="$(date -Iseconds)"
command=""
for arg in "$@"; do
  command+="$(printf '%q ' "$arg")"
done
command="${command% }"
raw_command="$*"
cmd_args=("$@")

# A configured command matches when the invocation is exactly its run string
# after shell word splitting, or substitutes its `targets` placeholder.
matches_configured_command() {
  local irun="$1" itargets="$2" prefix suffix
  if [ "$irun" = "$command" ]; then
    return 0
  fi
  if command -v python3 >/dev/null 2>&1 \
    && python3 -c 'import shlex, sys; sys.exit(0 if shlex.split(sys.argv[1]) == sys.argv[2:] else 1)' "$irun" "${cmd_args[@]}" 2>/dev/null; then
    return 0
  fi
  if [ -n "$itargets" ] && [[ "$irun" == *"$itargets"* ]]; then
    prefix="${irun%%"$itargets"*}"
    suffix="${irun#*"$itargets"}"
    if [[ "$command" == "$prefix"*"$suffix" ]] || [[ "$raw_command" == "$prefix"*"$suffix" ]]; then
      return 0
    fi
  fi
  return 1
}

sdlc="${root}/.agents/pipeline/bin/sdlc"
cfg_cmds=""
if [ -x "$sdlc" ]; then
  cfg_cmds="$(SDLC_ROOT="$root" "$sdlc" config resolve 2>/dev/null | jq -r '
    . as $r
    | (
        [ (((($r.commands // {}) | to_entries[]) | select(.key != "static"))
            | .key as $k | .value as $v
            | if ($v | type) == "string" then {id: $k, key: $k, cat: $k, run: $v, targets: ""}
              elif ($v | type) == "object" then {id: ($v.id // $k), key: $k, cat: $k, run: ($v.run // ""), targets: ($v.targets // "")}
              else empty end) ]
        + [ (if ((($r.commands // {}).static // null) | type) == "array" then
               (($r.commands // {}).static[]?
                | if type == "string" then {id: ., key: ., cat: "static", run: ., targets: ""}
                  elif type == "object" then {id: (.id // "static"), key: (.id // "static"), cat: "static", run: (.run // ""), targets: (.targets // "")}
                  else empty end)
             else empty end) ]
      )
    | .[] | select(.run != "") | [.id, .key, .cat, .run, .targets] | @tsv
  ' 2>/dev/null || true)"
fi

if [ -n "$command_id" ]; then
  command_found=0
  while IFS=$'\t' read -r idx ikey icat irun itargets; do
    [ -n "$idx" ] || continue
    [ "$idx" = "$command_id" ] || [ "$ikey" = "$command_id" ] || continue
    command_found=1
    [ -n "$category" ] || category="$icat"
    if ! matches_configured_command "$irun" "$itargets"; then
      echo "evidence: --command-id '$command_id' requires configured command '$irun' (got '$raw_command')" >&2
      exit 2
    fi
    break
  done <<< "$cfg_cmds"
  if [ "$command_found" -ne 1 ]; then
    echo "evidence: --command-id '$command_id' is not a configured command" >&2
    exit 2
  fi
else
  while IFS=$'\t' read -r idx ikey icat irun itargets; do
    [ -n "$idx" ] || continue
    if matches_configured_command "$irun" "$itargets"; then
      command_id="$idx"
      [ -n "$category" ] || category="$icat"
      break
    fi
  done <<< "$cfg_cmds"
fi

set +e
{
  printf '$ %s\n' "$command"
  "$@"
} > "$log" 2>&1
code=$?
set -e

rel_log="${log#"$root"/}"
lines="$(wc -l < "$log" | tr -d ' ')"
if [ "$code" -eq 0 ]; then
  echo "evidence: PASS $slug (exit=0, ${lines} lines, log=$rel_log)"
else
  echo "evidence: FAIL $slug (exit=$code, ${lines} lines, log=$rel_log)" >&2
  tail -n 25 "$log" >&2
fi

finished="$(date -Iseconds)"
jq -cn \
  --arg head "$head" \
  --arg slug "$slug" \
  --arg command "$command" \
  --arg commandId "$command_id" \
  --arg category "$category" \
  --argjson exit "$code" \
  --arg started "$started" \
  --arg finished "$finished" \
  --arg log "${log#"$root"/}" \
  '{head: $head, slug: $slug, command: $command, exit: $exit, startedAt: $started, finishedAt: $finished, log: $log}
   + (if $commandId == "" then {} else {commandId: $commandId} end)
   + (if $category == "" then {} else {category: $category} end)' \
  >> "$manifest"

exit "$code"
