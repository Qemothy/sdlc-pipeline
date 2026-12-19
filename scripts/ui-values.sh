#!/usr/bin/env bash
# UI consistency scan on the diff: flags raw colour literals and arbitrary
# pixel values added to UI files. Values belong to design tokens so one kind of
# element has one value.
#
# Usage: ui-values.sh [base-ref]
# Exit: 0 clean, 1 findings, 2 tooling failure.
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
manifest="$root/.agents/sdlc.json"
if ! command -v jq >/dev/null 2>&1; then echo "ui-values: jq is required" >&2; exit 2; fi
base_branch="main"
if [ -f "$manifest" ]; then base_branch="$(jq -r '.baseBranch // "main"' "$manifest")"; fi
base="${1:-}"
if [ -z "$base" ]; then
  base="$(git merge-base "origin/${base_branch}" HEAD 2>/dev/null || git merge-base "${base_branch}" HEAD 2>/dev/null || true)"
fi
[ -n "$base" ] || { echo "ui-values: cannot resolve a base ref" >&2; exit 2; }
git rev-parse --verify --quiet "${base}^{commit}" >/dev/null || { echo "ui-values: base '$base' is not a commit" >&2; exit 2; }

hits="$(git diff --unified=0 "$base"...HEAD -- '*.tsx' '*.jsx' '*.vue' '*.svelte' '*.astro' '*.css' '*.scss' |
  awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / { if (match($0, /\+[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
    /^\+/ && !/^\+\+\+/ { printf "%s\t%s\t%s\n", file, line, substr($0, 2); line++; next }
  ' | grep -E '#[0-9a-fA-F]{3,8}\b|rgba?\(|hsla?\(|[0-9]+px' | grep -vE 'var\(--|theme\(|token|from |import ' || true)"

if [ -n "$hits" ]; then
  printf '%s\n' "$hits" | while IFS=$'\t' read -r file line _; do
    printf 'ui-values: raw-value %s:%s\n' "$file" "$line"
  done
  exit 1
fi
echo "ui-values: clean"
