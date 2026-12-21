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

if [ -z "$command_id" ] || [ -z "$category" ]; then
  sdlc="${root}/.agents/pipeline/bin/sdlc"
  if [ -x "$sdlc" ]; then
    while IFS=$'\t' read -r idx icat irun; do
      [ -n "$idx" ] || continue
      [ "$irun" = "$command" ] || continue
      [ -n "$command_id" ] || command_id="$idx"
      [ -n "$category" ] || category="$icat"
      break
    done < <(SDLC_ROOT="$root" "$sdlc" config resolve 2>/dev/null | jq -r '
      . as $r
      | [
          (["unit","integration","e2e","coverageChanged","dependencyAudit","deadCode","architecture","performanceSample","build"] | .[] as $k
            | select($r.commands[$k] != null)
            | ($r.commands[$k]) as $v
            | {id: (if ($v | type) == "string" then $k elif ($v | type) == "object" then ($v.id // $k) else $k end),
               cat: $k,
               run: (if ($v | type) == "string" then $v elif ($v | type) == "object" then ($v.run // "") else "" end)})
          + [($r.commands.static // [])[]?
            | if type == "string" then {id: ., cat: "static", run: .}
              else {id: (.id // "static"), cat: "static", run: (.run // "")} end]
        ]
      | .[] | select(.run != "") | [.id, .cat, .run] | @tsv
    ' 2>/dev/null || true)
  fi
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
