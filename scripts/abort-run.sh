#!/usr/bin/env bash
# Stops one ticket run for good: interrupt the subagent session (and stop any
# legacy detached process tree if a pid file is present), release/teardown its
# preview, then record `aborted`. Keeps the worktree, branch, logs and partial
# artifacts; opens no PR and deletes nothing.
#
# Usage: abort-run.sh [--keep-env] <issue> "<reason>"
set -euo pipefail

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

keep_env=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep-env) keep_env=1; shift ;;
    -*) usage ;;
    *) break ;;
  esac
done

issue="${1:-}"
reason="${2:-aborted by the orchestrator}"
case "$issue" in
  '' | */* | *' '*) usage ;;
esac

root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue"
run="$dir/run.json"
[ -f "$run" ] || {
  echo "abort: missing .agent/$issue/run.json" >&2
  exit 1
}

if [ "$(jq -r '.status // empty' "$run")" = "ready" ]; then
  echo "abort: #$issue verifies ready; the PR belongs to the human" >&2
  exit 1
fi

sid="$(cat "$dir/session-id" 2>/dev/null || true)"
pid="$(cat "$dir/pid" 2>/dev/null || true)"

alive() {
  local p
  for p in "$@"; do
    [ -n "$p" ] || continue
    kill -0 "$p" 2>/dev/null && return 0
  done
  return 1
}

# Every descendant of the detached root, breadth first.
descendants() {
  local depth="$1" frontier=("$root_pid") next=() p c
  while [ ${#frontier[@]} -gt 0 ] && [ "$depth" -gt 0 ]; do
    next=()
    for p in "${frontier[@]}"; do
      while IFS= read -r c; do
        [ -n "$c" ] && next+=("$c")
      done < <(pgrep -P "$p" 2>/dev/null || true)
    done
    if [ ${#next[@]} -gt 0 ]; then
      printf '%s\n' "${next[@]}"
    fi
    frontier=("${next[@]}")
    depth=$((depth - 1))
  done
}

root_pid=""
if [ -n "$pid" ]; then
  if ps -o args= -p "$pid" 2>/dev/null | grep -q 'opencode'; then
    root_pid="$pid"
  else
    echo "abort: pid $pid is gone or no longer opencode; relying on the session" >&2
  fi
fi

pids=()
if [ -n "$root_pid" ]; then
  pids+=("$root_pid")
  while IFS= read -r child; do
    [ -n "$child" ] && pids+=("$child")
  done < <(descendants 20)
fi

# Graceful first: the documented way to stop a session.
if [ -n "$sid" ] && command -v opencode >/dev/null 2>&1; then
  opencode api POST "/api/session/$sid/interrupt" >/dev/null 2>&1 || true
  for _ in $(seq 1 10); do alive "${pids[@]}" || break; sleep 1; done
fi

if [ ${#pids[@]} -gt 0 ] && alive "${pids[@]}"; then
  kill -TERM "${pids[@]}" 2>/dev/null || true
  for _ in $(seq 1 15); do alive "${pids[@]}" || break; sleep 1; done
fi

if [ ${#pids[@]} -gt 0 ] && alive "${pids[@]}"; then
  kill -KILL "${pids[@]}" 2>/dev/null || true
  for _ in $(seq 1 5); do alive "${pids[@]}" || break; sleep 1; done
fi

if alive "${pids[@]}"; then
  echo "abort: #$issue still alive after SIGKILL: ${pids[*]}" >&2
  echo "abort: not recording aborted; the run would keep writing evidence" >&2
  exit 1
fi

# Environment lifecycle: release a pooled environment and tear down the aborted
# run's isolated worktree stack (unless --keep-env is passed). Runs against the
# worktree root even when no PR was opened. Best-effort; never blocks abort.
wdir=""
[ -f "$dir/worktree-path" ] && wdir="$(cat "$dir/worktree-path" 2>/dev/null || true)"
pr="$(jq -r '.pr // empty' "$run" 2>/dev/null || true)"
if [ -z "$pr" ] && [ -n "$wdir" ] && [ -f "$wdir/.agent/$issue/run.json" ]; then
  pr="$(jq -r '.pr // empty' "$wdir/.agent/$issue/run.json" 2>/dev/null || true)"
fi
env_root="${wdir:-$root}"
[ -d "$env_root" ] || env_root="$root"
sdlc_bin="$env_root/.agents/pipeline/bin/sdlc"
[ -x "$sdlc_bin" ] || sdlc_bin="$root/.agents/pipeline/bin/sdlc"
if [ "$keep_env" -eq 0 ] && [ -x "$sdlc_bin" ]; then
  caps="$(SDLC_ROOT="$env_root" "$sdlc_bin" environment capabilities --json 2>/dev/null || true)"
  dev_mode="$(SDLC_ROOT="$env_root" "$sdlc_bin" config get '.environment.dev.mode' 'none' 2>/dev/null || echo none)"
  preview_mode="$(SDLC_ROOT="$env_root" "$sdlc_bin" config get '.environment.preview.mode' 'ephemeral' 2>/dev/null || echo ephemeral)"
  if [ "$preview_mode" = "pool" ] && [ -n "$pr" ] && printf '%s' "$caps" | jq -e '.capabilities | index("release") != null' >/dev/null 2>&1; then
    SDLC_ROOT="$env_root" "$sdlc_bin" environment release "$pr" >/dev/null 2>&1 || true
  fi
  if printf '%s' "$caps" | jq -e '.capabilities | index("teardown") != null' >/dev/null 2>&1; then
    roles=()
    [ "$dev_mode" != "none" ] && roles+=("dev")
    case "$preview_mode" in
      ephemeral | pool) roles+=("preview") ;;
      dev) [ "$dev_mode" = "none" ] && roles+=("preview") ;;
    esac
    for role in "${roles[@]}"; do
      if [ "$role" = "preview" ] && [ -n "$pr" ]; then
        SDLC_ROOT="$env_root" "$sdlc_bin" environment teardown "$pr" --role preview >/dev/null 2>&1 || echo "abort: environment teardown preview failed (best-effort)" >&2
      else
        SDLC_ROOT="$env_root" "$sdlc_bin" environment teardown --role "$role" >/dev/null 2>&1 || echo "abort: environment teardown $role failed (best-effort)" >&2
      fi
    done
  fi
fi

at="$(date -Iseconds)"
tmp="$(mktemp)"
jq --arg reason "$reason" --arg at "$at" \
  '.status = "aborted" | .abortReason = $reason | .abortedAt = $at' \
  "$run" > "$tmp"
mv "$tmp" "$run"

echo "abort: #$issue aborted at $at"
