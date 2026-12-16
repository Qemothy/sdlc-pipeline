#!/usr/bin/env bash
# Shared delta classification for the review and handoff guards.
#
# A delta after a certified head is one of:
#   none       - same tree
#   docs-only  - only docs, evidence, and markdown files changed
#   test-only  - only tests, test config, docs, and evidence changed
#   source     - any product source file changed
#
# Callers source this file; it has no side effects.

is_doc_path() {
  case "$1" in
  .agent/* | docs/* | *.md) return 0 ;;
  *) return 1 ;;
  esac
}

is_test_path() {
  case "$1" in
  *.test.* | *.spec.* | */__tests__/*) return 0 ;;
  tests/* | test/* | e2e/*) return 0 ;;
  test_*.* | *_test.*) return 0 ;;
  scripts/test-integration.ts) return 0 ;;
  vitest.config.* | vitest.*.config.* | playwright.config.* | *playwright*.config.* | jest.config.* | pytest.ini | conftest.py | setup.cfg | tox.ini)
    return 0
    ;;
  *) return 1 ;;
  esac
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
