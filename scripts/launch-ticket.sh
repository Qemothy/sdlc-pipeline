#!/usr/bin/env bash
# Launches one ticket run, detached, in its own worktree, then records the
# orchestrator's run.json. Before the launch it archives the previous attempt's
# evidence under .agent/<n>/runs/<runId>/, so a relaunch never overwrites a run
# that stopped. It deletes nothing.
#
# Usage: launch-ticket.sh <issue> "<title>" "<prompt>" <base> [<dependsOn-csv>]
#   base: origin/main for a root, or the parent branch for a stacked child.
#
# Env:
#   OPENCODE   the opencode binary (default: on PATH, else ~/.opencode/bin)
#   REPO_DIR   the repository (default: the git toplevel of the current dir)
set -uo pipefail

usage() {
  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

issue="${1:-}"
title="${2:-}"
prompt="${3:-}"
base="${4:-}"
depends="${5:-}"
[ -n "$issue" ] && [ -n "$title" ] && [ -n "$prompt" ] || usage
[[ "$issue" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
  echo "launch: invalid ticket id '$issue'" >&2
  exit 2
}

REPO="$(git -C "${REPO_DIR:-.}" rev-parse --show-toplevel)"
if [ -z "$base" ]; then
  base_branch="main"
  if [ -f "$REPO/.agents/sdlc.json" ] && command -v jq >/dev/null 2>&1; then
    base_branch="$(jq -r '.baseBranch // "main"' "$REPO/.agents/sdlc.json")"
  fi
  base="origin/$base_branch"
fi
# The base must exist locally before launch: a worktree is a checkout of HEAD
# and a missing local commit would silently start the run from the wrong tree.
if ! git -C "$REPO" rev-parse --verify --quiet "${base}^{commit}" >/dev/null 2>&1; then
  echo "launch: base '$base' is not a local commit; fetch it before launching" >&2
  exit 1
fi
# OPENCODE is the binary override, but the session runtime also exports
# OPENCODE=1; only an executable path overrides, so a stray flag cannot turn
# the launch into `nohup: failed to run command '1'`.
if [ -n "${OPENCODE:-}" ] && [ -x "${OPENCODE}" ]; then
  OPENCODE="${OPENCODE}"
else
  OPENCODE="$(command -v opencode || echo "$HOME/.opencode/bin/opencode")"
fi
DIR="$REPO/.agent/$issue"
mkdir -p "$DIR"

# Refuse while a previous attempt is still alive: never two agents on one ticket.
if [ -f "$DIR/pid" ] && kill -0 "$(cat "$DIR/pid")" 2>/dev/null; then
  echo "launch: #$issue still has a live run (pid $(cat "$DIR/pid")); abort it first" >&2
  exit 1
fi

# Archive the previous attempt, if any. Everything except runs/ moves, so the
# evidence of a stopped run survives the relaunch.
if [ -f "$DIR/run.json" ] || [ -f "$DIR/run.log" ]; then
  prior="$(jq -r '.runId // empty' "$DIR/run.json" 2>/dev/null || true)"
  stamp="${prior:-prior-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  archive="$DIR/runs/$stamp"
  n=2
  while [ -e "$archive" ]; do
    archive="$DIR/runs/$stamp-$n"
    n=$((n + 1))
  done
  stamp="$(basename "$archive")"
  mkdir -p "$archive"
  while IFS= read -r -d '' item; do
    mv "$item" "$archive/"
  done < <(find "$DIR" -mindepth 1 -maxdepth 1 ! -name runs -print0)
  echo "launch: archived the previous attempt to .agent/$issue/runs/$stamp"
fi

started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
runId="${issue}-${started}"

# Launch detached so the run survives the orchestrator going idle. Never
# --archived: a ticket run must stay visible in the session list.
setsid nohup "$OPENCODE" run \
  --worktree "sdlc-${issue}" \
  --agent implementer \
  --auto \
  --format json \
  --title "sdlc #${issue}" \
  "$prompt" \
  > "$DIR/run.log" 2>&1 < /dev/null &
pid=$!
echo "$pid" > "$DIR/pid"

# Poll up to 60 seconds for the session id (first JSON line) and the worktree.
SID=""
WDIR=""
for _ in $(seq 1 12); do
  SID="$(grep -o '"sessionID":"ses_[^"]*"' "$DIR/run.log" 2>/dev/null | head -1 | cut -d'"' -f4 || true)"
  if [ -n "$SID" ]; then
    WDIR="$("$OPENCODE" session list --format json 2>/dev/null \
      | jq -r --arg s "$SID" '.[] | select(.id==$s) | .directory' 2>/dev/null \
      | head -1 || true)"
  fi
  if [ -n "$SID" ] && [ -n "$WDIR" ]; then break; fi
  sleep 5
done

[ -n "$SID" ] && printf '%s' "$SID" > "$DIR/session-id"
[ -n "$WDIR" ] && printf '%s' "$WDIR" > "$DIR/worktree-path"

# Worktrees do not populate submodules; make the pinned pipeline, manifest and
# adapters present before the implementer's first skill load.
if [ -n "$WDIR" ] && [ -f "$REPO/.gitmodules" ]; then
  git -C "$WDIR" submodule update --init --recursive >/dev/null 2>&1 || true
fi

if [ -z "$depends" ]; then
  deps_json='[]'
else
  deps_json="$(printf '%s' "$depends" | jq -R 'split(",") | map(select(length>0) | tonumber)')"
fi

jq -n \
  --argjson issue "$issue" \
  --arg runId "$runId" \
  --arg title "$title" \
  --arg worktree "${WDIR:-}" \
  --arg session "${SID:-}" \
  --argjson pid "$pid" \
  --arg base "$base" \
  --argjson dependsOn "$deps_json" \
  --arg startedAt "$started" \
  '{
    issue: $issue,
    runId: $runId,
    title: $title,
    branch: null,
    worktree: (if $worktree=="" then null else $worktree end),
    session: (if $session=="" then null else $session end),
    pid: $pid,
    pr: null,
    preview: null,
    dependsOn: $dependsOn,
    base: $base,
    status: "running",
    startedAt: $startedAt
  }' > "$DIR/run.json"

echo "LAUNCHED issue=$issue pid=$pid session=${SID:-NONE} worktree=${WDIR:-NONE}"
