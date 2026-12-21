#!/usr/bin/env bash
# Mirrors a finished run's artifacts from its worktree back into the main
# checkout and keeps the orchestrator's run.json fields (runId, pid, preview).
# Orchestrator control files (pid, session-id, worktree-path, run.log) are not
# in the worktree's .agent/, so they are left alone.
#
# Usage: finish-ticket.sh [--keep-env] <issue>
set -uo pipefail

keep_env=0
issue=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keep-env) keep_env=1; shift ;;
    -*) echo "finish: unknown flag '$1'" >&2; exit 2 ;;
    *) [ -z "$issue" ] && issue="$1" || { echo "finish: unexpected argument '$1'" >&2; exit 2; }; shift ;;
  esac
done
[ -n "$issue" ] || {
  echo "finish: usage: finish-ticket.sh [--keep-env] <issue>" >&2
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
session="$(jq -r '.session // empty' "$DST/run.json" 2>/dev/null || true)"
if [ -z "$session" ] && [ -f "$DST/session-id" ]; then
  session="$(cat "$DST/session-id" 2>/dev/null || true)"
fi

# The worktree is authoritative for everything the implementer writes. Round
# history under reports/rounds/ comes with it.
cp -a "$SRC/." "$DST/"

preview=""
if [ -f "$DST/reports/preview.md" ]; then
  preview="$(grep -iE '^- URL:' "$DST/reports/preview.md" 2>/dev/null \
    | head -1 | sed -E 's/^- URL:[[:space:]]*//' | grep -oE 'https?://[^ )]+' | head -1 || true)"
fi

# Environment lifecycle: release a pooled environment and tear down the
# worktree's isolated stack when configured (unless --keep-env is passed).
# Always run against the ticket's worktree root so per-worktree resources are
# cleaned up even when no PR was opened. Best-effort: never fails the mirror.
pr="$(jq -r '.pr // empty' "$DST/run.json" 2>/dev/null || true)"
env_root="$WDIR"
[ -d "$env_root" ] || env_root="$REPO"
sdlc_bin="$env_root/.agents/pipeline/bin/sdlc"
[ -x "$sdlc_bin" ] || sdlc_bin="$REPO/.agents/pipeline/bin/sdlc"
if [ "$keep_env" -eq 0 ] && [ -x "$sdlc_bin" ]; then
  caps="$(SDLC_ROOT="$env_root" "$sdlc_bin" environment capabilities --json 2>/dev/null || true)"
  dev_mode="$(SDLC_ROOT="$env_root" "$sdlc_bin" config get '.environment.dev.mode' 'none' 2>/dev/null || echo none)"
  preview_mode="$(SDLC_ROOT="$env_root" "$sdlc_bin" config get '.environment.preview.mode' 'ephemeral' 2>/dev/null || echo ephemeral)"
  if [ "$preview_mode" = "pool" ] && [ -n "$pr" ] && printf '%s' "$caps" | jq -e '.capabilities | index("release") != null' >/dev/null 2>&1; then
    SDLC_ROOT="$env_root" "$sdlc_bin" environment release "$pr" >/dev/null 2>&1 || echo "finish: environment release $pr failed (best-effort)" >&2
  fi
  teardown_on_finish="$(SDLC_ROOT="$env_root" "$sdlc_bin" config get '.environment.preview.teardownOnFinish' 'false' 2>/dev/null || echo false)"
  if [ "$teardown_on_finish" = "true" ] && printf '%s' "$caps" | jq -e '.capabilities | index("teardown") != null' >/dev/null 2>&1; then
    roles=()
    [ "$dev_mode" != "none" ] && roles+=("dev")
    case "$preview_mode" in
      ephemeral | pool) roles+=("preview") ;;
      dev) [ "$dev_mode" = "none" ] && roles+=("preview") ;;
    esac
    for role in "${roles[@]}"; do
      if [ "$role" = "preview" ] && [ -n "$pr" ]; then
        SDLC_ROOT="$env_root" "$sdlc_bin" environment teardown "$pr" --role preview >/dev/null 2>&1 || echo "finish: environment teardown preview failed (best-effort)" >&2
      else
        SDLC_ROOT="$env_root" "$sdlc_bin" environment teardown --role "$role" >/dev/null 2>&1 || echo "finish: environment teardown $role failed (best-effort)" >&2
      fi
    done
  fi
fi

tmp="$(mktemp)"
jq --arg runId "$runId" --arg pid "$pid" --arg sid "$session" --arg pv "$preview" '
  (if $runId=="" then . else .runId=$runId end)
  | (if $pid=="" then . else .pid=($pid|tonumber) end)
  | (if $sid=="" then . else .session=$sid end)
  | (if $pv=="" then . else .preview=$pv end)
' "$DST/run.json" > "$tmp" && mv "$tmp" "$DST/run.json"

echo "--- mirrored run.json for $issue ---"
cat "$DST/run.json"
