#!/usr/bin/env bash
# Shared helpers for pipeline scripts. Source after setting `root`.
# shellcheck shell=bash

sdlc_root() {
  git rev-parse --show-toplevel 2>/dev/null || pwd
}

sdlc_manifest_path() {
  printf '%s/.agents/sdlc.json\n' "${root:-$(sdlc_root)}"
}

# Resolved configuration: core defaults <- selected stack packs <- manifest.
sdlc_config_resolve() {
  local r bin
  r="${root:-$(sdlc_root)}"
  bin="$r/.agents/pipeline/bin/sdlc"
  if [ -x "$bin" ]; then
    SDLC_ROOT="$r" "$bin" config resolve
  elif [ -f "$r/.agents/sdlc.json" ]; then
    jq -c . "$r/.agents/sdlc.json"
  else
    echo '{}'
  fi
}

sdlc_config_get() {
  local path="$1" default="${2:-}"
  local resolved
  resolved="$(sdlc_config_resolve)"
  jq -r --arg p "$path" --arg d "$default" '
    ($p | ltrimstr(".") | split(".") | map(if test("^[0-9]+$") then tonumber else . end)) as $path
    | (try getpath($path) catch null) as $v
    | if $v == null then $d
      elif ($v | type) == "boolean" or ($v | type) == "number" then ($v | tostring)
      elif ($v | type) == "string" then $v
      else ($v | tojson) end
  ' <<< "$resolved" 2>/dev/null || printf '%s\n' "$default"
}

sdlc_manifest_get() {
  sdlc_config_get "$@"
}

sdlc_default_branch() {
  local branch
  branch="$(sdlc_config_get ".baseBranch" "main")"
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
  local sdlc r
  r="${root:-$(sdlc_root)}"
  sdlc="$r/.agents/pipeline/bin/sdlc"
  if [ ! -x "$sdlc" ]; then
    echo "sdlc: dispatcher not found at $sdlc (run .agents/pipeline/bin/sdlc doctor)" >&2
    return 2
  fi
  SDLC_ROOT="${root:-$(sdlc_root)}" "$sdlc" "$@"
}

# Bash pattern match supporting a leading **/ as zero or more directories.
# shellcheck disable=SC2053 # the right-hand sides are glob patterns by design
sdlc_glob_match() {
  local path="$1" pat="$2"
  [[ "$path" == $pat ]] && return 0
  case "$pat" in
    '**/'*) [[ "$path" == ${pat#'**/'} ]] && return 0 ;;
  esac
  return 1
}

# sdlc_matches_any <path> <patterns...>
sdlc_matches_any() {
  local path="$1"
  shift
  local pat
  for pat in "$@"; do
    sdlc_glob_match "$path" "$pat" && return 0
  done
  return 1
}

# Normalize one command key to JSON: string -> {id,run}; object kept with id;
# arrays returned unchanged (used by static).
sdlc_command_json() {
  local name="$1"
  sdlc_config_resolve | jq -c --arg k "$name" '
    .commands[$k] as $v
    | if $v == null then empty
      elif ($v | type) == "string" then {id: $k, run: $v}
      elif ($v | type) == "object" then ($v + {id: ($v.id // $k)})
      elif ($v | type) == "array" then $v
      else empty end
  '
}

# Run string for a named command; optional targets replaces the placeholder.
sdlc_command_run() {
  local name="$1"
  local targets="${2:-}"
  local targets_set=0
  [ $# -ge 2 ] && targets_set=1
  local entry
  entry="$(sdlc_command_json "$name")"
  [ -n "$entry" ] || return 1
  local run
  run="$(printf '%s' "$entry" | jq -r '
    if type == "array" then empty
    elif (.run // null) != null then .run
    else "" end
  ')"
  [ -n "$run" ] || return 1
  if [ "$targets_set" -eq 1 ]; then
    local placeholder
    placeholder="$(printf '%s' "$entry" | jq -r '.targets // empty')"
    if [ -n "$placeholder" ]; then
      run="${run//"$placeholder"/$targets}"
    fi
  fi
  printf '%s\n' "$run"
}

# All static-category commands as a JSON array of {id, run, ...}.
sdlc_static_commands_json() {
  sdlc_config_resolve | jq -c '
    . as $r
    | if (($r.commands.static // null) | type) == "array" and (($r.commands.static // []) | length) > 0 then
        $r.commands.static | map(if type == "string" then {id: ., run: .} else . end)
      else
        ["typecheck", "lint", "formatCheck"]
        | map(select(. as $k | ($r.commands // {}) | has($k)))
        | map(. as $k | ($r.commands[$k]) |
            if type == "string" then {id: $k, run: .}
            elif type == "object" then (. + {id: (.id // $k)})
            else empty end)
      end
  '
}

# Configured reviewer names, one per line.
sdlc_reviewer_names() {
  sdlc_config_resolve | jq -r '.models.reviewerList[]?.name // empty'
}

# Source per-worktree isolated environment variables when present.
sdlc_env_source() {
  local r env_file
  r="${root:-$(sdlc_root)}"
  env_file="$r/.runtime/env.sh"
  if [ -f "$env_file" ]; then
    set -a
    # shellcheck disable=SC1090
    source "$env_file"
    set +a
  fi
}

# Declared or default environment requirement ("none" | "dev" | "preview") for a command.
sdlc_command_needs_env() {
  local name="$1" explicit
  explicit="$(sdlc_command_json "$name" 2>/dev/null | jq -r 'if type == "object" then (.needsEnv // "") else "" end' 2>/dev/null || true)"
  if [ -n "$explicit" ]; then
    printf '%s\n' "$explicit"
    return 0
  fi
  case "$name" in
    integration) printf 'dev\n' ;;
    e2e) printf 'preview\n' ;;
    *) printf 'none\n' ;;
  esac
}

# Deterministic audit+review round budget for an issue.
# Prefers the immutable .roundBudget stamped into .agent/<issue>/run.json at
# plan pass. When absent, reads .complexity (simple|medium|complex) and
# resolves .gates.complexityRounds.<complexity> (defaults: 1/2/3). Falls back
# to .gates.reviewRounds (default 3) only when run.json has no complexity.
sdlc_round_budget() {
  local issue="$1"
  local r run_file complexity recorded budget default_for_level
  r="${root:-$(sdlc_root)}"
  run_file="$r/.agent/$issue/run.json"
  complexity=""
  recorded=""
  if [ -f "$run_file" ]; then
    complexity="$(jq -r '.complexity // empty' "$run_file" 2>/dev/null || true)"
    recorded="$(jq -r '.roundBudget // empty' "$run_file" 2>/dev/null || true)"
  fi
  case "$recorded" in
    '' | *[!0-9]*) recorded="" ;;
  esac
  if [ -n "$recorded" ] && [ "$recorded" -ge 1 ]; then
    printf '%s\n' "$recorded"
    return 0
  fi
  case "$complexity" in
    simple) default_for_level=1 ;;
    medium) default_for_level=2 ;;
    complex) default_for_level=3 ;;
    *) default_for_level="" ;;
  esac
  if [ -n "$default_for_level" ]; then
    budget="$(sdlc_config_get ".gates.complexityRounds.$complexity" "$default_for_level")"
  else
    budget="$(sdlc_config_get ".gates.reviewRounds" "3")"
  fi
  case "$budget" in
    '' | *[!0-9]*) budget="${default_for_level:-3}" ;;
  esac
  [ "$budget" -ge 1 ] || budget="${default_for_level:-3}"
  printf '%s\n' "$budget"
}
