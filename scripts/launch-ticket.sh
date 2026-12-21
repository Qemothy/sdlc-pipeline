#!/usr/bin/env bash
# Prepares an isolated worktree and orchestrator run.json for one ticket run
# before the orchestrator spawns the `implementer` subagent. Before preparing,
# it archives any previous attempt's evidence under .agent/<n>/runs/<runId>/,
# so a relaunch never overwrites a run that stopped. It deletes nothing.
#
# Usage:
#   launch-ticket.sh <issue> "<title>" [<base>] [<dependsOn-csv>]
#   launch-ticket.sh --session <issue> <session-id>
#
# Env:
#   REPO_DIR       the repository (default: the git toplevel of the current dir)
#   WORKTREE_ROOT  directory holding ticket worktrees (default: <parent>/.worktrees/<repo>)
#   WORKTREE_DIR   explicit worktree path (overrides WORKTREE_ROOT)
set -uo pipefail

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

REPO="$(git -C "${REPO_DIR:-.}" rev-parse --show-toplevel)"

if [ "${1:-}" = "--session" ]; then
  issue="${2:-}"
  sid="${3:-}"
  [ -n "$issue" ] && [ -n "$sid" ] || usage
  [[ "$issue" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
    echo "launch: invalid ticket id '$issue'" >&2
    exit 2
  }
  DIR="$REPO/.agent/$issue"
  [ -f "$DIR/run.json" ] || {
    echo "launch: missing .agent/$issue/run.json" >&2
    exit 1
  }
  printf '%s' "$sid" > "$DIR/session-id"
  tmp="$(mktemp)"
  jq --arg s "$sid" '.session = $s' "$DIR/run.json" > "$tmp" && mv "$tmp" "$DIR/run.json"
  echo "RECORDED issue=$issue session=$sid"
  exit 0
fi

issue="${1:-}"
title="${2:-}"
base="${3:-}"
depends="${4:-}"
[ -n "$issue" ] && [ -n "$title" ] || usage
[[ "$issue" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
  echo "launch: invalid ticket id '$issue'" >&2
  exit 2
}

if [ -z "$base" ]; then
  base_branch="main"
  if [ -x "$REPO/.agents/pipeline/bin/sdlc" ]; then
    base_branch="$(SDLC_ROOT="$REPO" "$REPO/.agents/pipeline/bin/sdlc" config get .baseBranch main 2>/dev/null || echo main)"
  elif [ -f "$REPO/.agents/sdlc.json" ] && command -v jq >/dev/null 2>&1; then
    base_branch="$(jq -r '.baseBranch // "main"' "$REPO/.agents/sdlc.json")"
  fi
  [ -n "$base_branch" ] || base_branch="main"
  if git -C "$REPO" rev-parse --verify --quiet "origin/${base_branch}^{commit}" >/dev/null 2>&1; then
    base="origin/$base_branch"
  else
    base="$base_branch"
  fi
fi
# The base must exist locally before launch: a worktree checks out a local
# commit and a missing commit would fail or start from the wrong tree.
if ! git -C "$REPO" rev-parse --verify --quiet "${base}^{commit}" >/dev/null 2>&1; then
  echo "launch: base '$base' is not a local commit; fetch it before launching" >&2
  exit 1
fi

DIR="$REPO/.agent/$issue"
mkdir -p "$DIR"

# Refuse while a previous attempt is still active: never two agents on one ticket.
if [ -f "$DIR/pid" ] && kill -0 "$(cat "$DIR/pid")" 2>/dev/null; then
  echo "launch: #$issue still has a live run (pid $(cat "$DIR/pid")); abort it first" >&2
  exit 1
fi
if [ -f "$DIR/run.json" ] && [ "$(jq -r '.status // empty' "$DIR/run.json" 2>/dev/null || true)" = "running" ]; then
  echo "launch: #$issue already has a running attempt in .agent/$issue/run.json; abort it first" >&2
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

if [ -n "${WORKTREE_DIR:-}" ]; then
  WDIR="$WORKTREE_DIR"
else
  wt_root="${WORKTREE_ROOT:-$(dirname "$REPO")/.worktrees/$(basename "$REPO")}"
  WDIR="$wt_root/sdlc-${issue}"
  n=2
  while [ -e "$WDIR" ]; do
    WDIR="$wt_root/sdlc-${issue}-${n}"
    n=$((n + 1))
  done
fi

mkdir -p "$(dirname "$WDIR")"
if ! git -C "$REPO" worktree add --detach "$WDIR" "$base" >&2; then
  echo "launch: failed to create worktree at $WDIR for base '$base'" >&2
  exit 1
fi

# Worktrees do not populate submodules; make the pinned pipeline, manifest and
# adapters present before the implementer subagent's first skill load.
if [ -f "$REPO/.gitmodules" ]; then
  git -C "$WDIR" submodule update --init --recursive >/dev/null 2>&1 || true
fi

# Provision an isolated per-worktree environment when configured so parallel
# tickets never collide on databases, search indexes, or ports.
if [ -x "$WDIR/.agents/pipeline/bin/sdlc" ]; then
  dev_mode="$(SDLC_ROOT="$WDIR" "$WDIR/.agents/pipeline/bin/sdlc" config get '.environment.dev.mode' 'none' 2>/dev/null || echo none)"
  preview_mode="$(SDLC_ROOT="$WDIR" "$WDIR/.agents/pipeline/bin/sdlc" config get '.environment.preview.mode' 'none' 2>/dev/null || echo none)"
  preview_avail="$(SDLC_ROOT="$WDIR" "$WDIR/.agents/pipeline/bin/sdlc" config get '.environment.preview.availableAt' 'draft-pr' 2>/dev/null || echo draft-pr)"
  init_roles=()
  if [ "$dev_mode" != "none" ]; then
    init_roles+=("dev")
  fi
  if { [ "$preview_mode" = "ephemeral" ] || [ "$preview_mode" = "pool" ]; } && [ "$preview_avail" = "worktree" ]; then
    init_roles+=("preview")
  fi
  if [ "${#init_roles[@]}" -gt 0 ]; then
    caps="$(SDLC_ROOT="$WDIR" "$WDIR/.agents/pipeline/bin/sdlc" environment capabilities --json 2>/dev/null || true)"
    if ! printf '%s' "$caps" | jq -e '.capabilities | index("init") != null' >/dev/null 2>&1; then
      echo "launch: environment adapter lacks init capability required for role(s): ${init_roles[*]}" >&2
      exit 1
    fi
    for init_role in "${init_roles[@]}"; do
      if ! SDLC_ROOT="$WDIR" "$WDIR/.agents/pipeline/bin/sdlc" environment init --role "$init_role" >&2; then
        echo "launch: environment init --role $init_role failed in $WDIR" >&2
        exit 1
      fi
    done
  fi
fi

printf '%s' "$WDIR" > "$DIR/worktree-path"

if [ -z "$depends" ]; then
  deps_json='[]'
else
  deps_json="$(printf '%s' "$depends" | jq -R 'split(",") | map(select(length>0))')"
fi

jq -n \
  --arg issue "$issue" \
  --arg runId "$runId" \
  --arg title "$title" \
  --arg worktree "$WDIR" \
  --arg base "$base" \
  --argjson dependsOn "$deps_json" \
  --arg startedAt "$started" \
  '{
    issue: $issue,
    runId: $runId,
    title: $title,
    branch: null,
    worktree: $worktree,
    session: null,
    pid: null,
    pr: null,
    preview: null,
    dependsOn: $dependsOn,
    base: $base,
    status: "running",
    startedAt: $startedAt
  }' > "$DIR/run.json"

echo "PREPARED issue=$issue worktree=$WDIR base=$base runId=$runId"
