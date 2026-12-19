#!/usr/bin/env bash
# Shared delta classification for the review and handoff guards.
#
# A delta after a certified head is one of:
#   none       - same tree
#   docs-only  - only docs, evidence, and markdown files changed
#   test-only  - only tests, test config, docs, and evidence changed
#   source     - any product source file changed
#
# Path classes come from the resolved configuration (core + stack packs +
# manifest); no language extensions live in this script.
# Callers source this file; it has no side effects.

if ! declare -F sdlc_config_resolve >/dev/null 2>&1; then
  # shellcheck source=lib.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
fi

_SDLC_DELTA_LOADED=0
_SDLC_DELTA_ROOT=""
declare -a _SDLC_DOC_PATS=()
declare -a _SDLC_TEST_PATS=()

_sdlc_delta_load() {
  local current
  current="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  if [ "$_SDLC_DELTA_LOADED" -eq 1 ] && [ "$_SDLC_DELTA_ROOT" = "$current" ]; then
    return 0
  fi
  local cfg
  cfg="$(sdlc_config_resolve)" || return 2
  mapfile -t _SDLC_DOC_PATS < <(printf '%s' "$cfg" | jq -r '.paths.docs[]?')
  mapfile -t _SDLC_TEST_PATS < <(printf '%s' "$cfg" | jq -r '((.paths.tests // []) + (.paths.testsConfig // []))[]?')
  _SDLC_DELTA_ROOT="$current"
  _SDLC_DELTA_LOADED=1
  return 0
}

is_doc_path() {
  _sdlc_delta_load || return 2
  [ "${#_SDLC_DOC_PATS[@]}" -gt 0 ] || return 1
  sdlc_matches_any "$1" "${_SDLC_DOC_PATS[@]}"
}

is_test_path() {
  _sdlc_delta_load || return 2
  [ "${#_SDLC_TEST_PATS[@]}" -gt 0 ] || return 1
  sdlc_matches_any "$1" "${_SDLC_TEST_PATS[@]}"
}

changed_paths() {
  git diff --name-only "$1" "$2"
}

delta_kind() {
  local base="$1"
  local head="$2"
  local path
  local any_test=0
  local any_change=0

  if [ "$base" = "$head" ]; then
    echo none
    return 0
  fi

  while IFS= read -r path; do
    [ -n "$path" ] || continue
    any_change=1
    if is_doc_path "$path"; then
      continue
    fi
    if is_test_path "$path"; then
      any_test=1
      continue
    fi
    echo source
    return 0
  done < <(changed_paths "$base" "$head")

  if [ "$any_change" -eq 0 ]; then
    echo none
  elif [ "$any_test" -eq 1 ]; then
    echo test-only
  else
    echo docs-only
  fi
}

source_delta_paths() {
  local base="$1"
  local head="$2"
  local path

  while IFS= read -r path; do
    [ -n "$path" ] || continue
    if is_doc_path "$path" || is_test_path "$path"; then
      continue
    fi
    printf '%s\n' "$path"
  done < <(changed_paths "$base" "$head")
}
