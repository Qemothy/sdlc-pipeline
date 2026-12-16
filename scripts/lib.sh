#!/usr/bin/env bash
# Shared helpers for pipeline scripts. Source after setting `root`.
# shellcheck shell=bash

sdlc_root() {
  git rev-parse --show-toplevel 2>/dev/null || pwd
}

sdlc_manifest_path() {
  printf '%s/.agents/sdlc.json\n' "${root:-$(sdlc_root)}"
}

sdlc_manifest_get() {
  local path="$1" default="${2:-}"
  local manifest
  manifest="$(sdlc_manifest_path)"
  [ -f "$manifest" ] || { printf '%s\n' "$default"; return 0; }
  jq -r --arg p "$path" --arg d "$default" '
    ($p | ltrimstr(".") | split(".") | map(if test("^[0-9]+$") then tonumber else . end)) as $path
    | (try getpath($path) catch null) as $v
    | if $v == null then $d
      elif ($v | type) == "boolean" or ($v | type) == "number" then ($v | tostring)
      elif ($v | type) == "string" then $v
      else ($v | tojson) end
  ' "$manifest" 2>/dev/null || printf '%s\n' "$default"
}

sdlc_default_branch() {
  local branch
  branch="$(sdlc_manifest_get ".baseBranch" "main")"
  printf '%s\n' "${branch:-main}"
}

# A usable git ref for the default branch: origin/<base> when present, else <base>.
sdlc_base_ref() {
  local branch ref
  branch="$(sdlc_default_branch)"
  ref="origin/$branch"
  if git rev-parse --verify --quiet "${ref}^{commit}" >/dev/null 2>&1; then
    printf '%s\n' "$ref"
  elif git rev-parse --verify --quiet "${branch}^{commit}" >/dev/null 2>&1; then
    printf '%s\n' "$branch"
  else
    printf '%s\n' "$ref"
  fi
}

sdlc_dispatch() {
  local sdlc="${root:-$(sdlc_root)}/.agents/pipeline/bin/sdlc"
  if [ ! -x "$sdlc" ]; then
    echo "sdlc: dispatcher not found at $sdlc (run .agents/pipeline/bin/sdlc doctor)" >&2
    return 2
  fi
  SDLC_ROOT="${root:-$(sdlc_root)}" "$sdlc" "$@"
}
