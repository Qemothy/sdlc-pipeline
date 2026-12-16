#!/usr/bin/env bash
# Mirrors a finished run's artifacts from its worktree back into the main
# checkout and keeps the orchestrator's run.json fields (runId, pid, preview).
# Orchestrator control files (pid, session-id, worktree-path, run.log) are not
# in the worktree's .agent/, so they are left alone.
#
# Usage: finish-ticket.sh <issue>
set -uo pipefail

issue="${1:-}"
[ -n "$issue" ] || {
  echo "finish: usage: finish-ticket.sh <issue>" >&2
  exit 2
}
case "$issue" in
  */* | *' '*) echo "finish: invalid ticket id '$issue'" >&2; exit 2 ;;
esac

REPO="$(git -C "${REPO_DIR:-.}" rev-parse --show-toplevel)"
DST="$REPO/.agent/$issue"
WDIR="$(cat "$DST/worktree-path" 2>/dev/null || true)"
[ -n "$WDIR" ] || { echo "finish: no worktree-path for $issue" >&2; exit 1; }
SRC="$WDIR/.agent/$issue"
[ -d "$SRC" ] || { echo "finish: no $SRC" >&2; exit 1; }

runId="$(jq -r '.runId // empty' "$DST/run.json" 2>/dev/null || true)"
pid="$(jq -r '.pid // empty' "$DST/run.json" 2>/dev/null || true)"

# The worktree is authoritative for everything the implementer writes. Round
# history under reports/rounds/ comes with it.
cp -a "$SRC/." "$DST/"

preview=""
if [ -f "$DST/reports/preview.md" ]; then
  preview="$(grep -iE '^- URL:' "$DST/reports/preview.md" 2>/dev/null \
    | head -1 | sed -E 's/^- URL:[[:space:]]*//' | grep -oE 'https?://[^ )]+' | head -1 || true)"
fi

tmp="$(mktemp)"
jq --arg runId "$runId" --arg pid "$pid" --arg pv "$preview" '
  (if $runId=="" then . else .runId=$runId end)
  | (if $pid=="" then . else .pid=($pid|tonumber) end)
  | (if $pv=="" then . else .preview=$pv end)
' "$DST/run.json" > "$tmp" && mv "$tmp" "$DST/run.json"

echo "--- mirrored run.json for $issue ---"
cat "$DST/run.json"
