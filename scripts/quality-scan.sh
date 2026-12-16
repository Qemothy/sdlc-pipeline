#!/usr/bin/env bash
# Floor scan: flags what this diff adds or removes that lowers the quality bar.
# The agent's own check stamp is not evidence of this; handoff re-runs it.
#
# Usage: quality-scan.sh <base-ref>
#        (no argument: merge-base with origin/<baseBranch>)
#
# Exit: 0 clean, 1 a bar-lowering change was found, 2 tooling failure.
#
# Covered moves:
#   - suppressions, skipped or focused tests, and stubs added to source
#   - empty catch blocks added to source
#   - test files deleted (renames count as delete + add, so a moved test is seen)
#   - exceptions added to the dependency audit allowlist
#   - any line about a coverage threshold changed
#   - any line removed from protected files (AGENTS.md, required-checks ruleset)
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
manifest="$root/.agents/sdlc.json"

cfg() {
  local path="$1" default="$2"
  if [ -f "$manifest" ] && command -v jq >/dev/null 2>&1; then
    jq -r --arg p "$path" --arg d "$default" '
      ($p | ltrimstr(".") | split(".")) as $path
      | (try getpath($path) catch null) as $v
      | if $v == null then $d
        elif ($v | type) == "string" then $v
        else ($v | tojson) end
    ' "$manifest" 2>/dev/null || printf '%s\n' "$default"
  else
    printf '%s\n' "$default"
  fi
}

base_branch="$(cfg ".baseBranch" "main")"
allowlist_file="$(cfg ".quality.allowlistFile" "scripts/audit-allowlist.json")"
coverage_script="$(cfg ".quality.coverageScript" "scripts/coverage-changed.ts")"
protected="$(cfg ".quality.protectedFiles" '["AGENTS.md",".github/rulesets/main.json"]')"

base="${1:-}"
if [ -z "$base" ]; then
  if git rev-parse --verify --quiet "origin/${base_branch}^{commit}" >/dev/null 2>&1; then
    base="origin/${base_branch}"
  else
    base="$base_branch"
  fi
  base="$(git merge-base "$base" HEAD 2>/dev/null)" || {
    echo "quality-scan: cannot resolve origin/${base_branch}; pass a base ref" >&2
    exit 2
  }
fi
git rev-parse --verify --quiet "${base}^{commit}" > /dev/null || {
  echo "quality-scan: base '$base' is not a commit" >&2
  exit 2
}

suppress='@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|istanbul ignore|nosemgrep|gitleaks:allow|# noqa|# type: ignore|\.skip\(|\.only\(|\.todo\(|\bxit\(|\bxdescribe\(|\bas any\b|// *allow\(|pytest\.mark\.skip|unittest\.skip|#pragma: no cover'
stub='throw new Error\([^)]*Not implemented|raise NotImplementedError|catch[[:space:]]*(\([^)]*\))?[[:space:]]*\{[[:space:]]*\}|except[[:space:]]*:[[:space:]]*pass'

fail=0
flag() {
  echo "quality-scan: $1"
  shift
  printf '%s\n' "$@"
  fail=1
}
added_lines() {
  grep -E '^\+' | grep -vE '^\+\+\+' || true
}

added_source="$(git diff "$base"...HEAD -- '*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.cjs' '*.sql' '*.py' '*.go' '*.rs' '*.rb' '*.java' '*.kt' '*.php' '*.cs' '*.sh' \
  | added_lines)"
source_hits="$(printf '%s\n' "$added_source" | grep -E "$suppress|$stub" || true)"
if [ -n "$source_hits" ]; then
  flag "forbidden patterns added (suppressions, skipped tests, stubs, empty catches):" "$source_hits"
fi

deleted_tests="$(git diff --no-renames --name-only --diff-filter=D "$base"...HEAD \
  | grep -E '(\.(test|spec)\.[cm]?[jt]sx?$|(^|/)test_[^/]+\.py$|(^|/)[^/]+_test\.(py|go)$|(^|/)tests?/)' || true)"
if [ -n "$deleted_tests" ]; then
  flag "test files deleted:" "$deleted_tests"
fi

if [ -n "$allowlist_file" ] && [ "$allowlist_file" != "null" ]; then
  allowlist_added="$(git diff "$base"...HEAD -- "$allowlist_file" | added_lines)"
  if [ -n "$allowlist_added" ]; then
    flag "exception added to $allowlist_file (a human adds exceptions):" "$allowlist_added"
  fi
fi

if [ -n "$coverage_script" ] && [ "$coverage_script" != "null" ]; then
  threshold_changed="$(git diff "$base"...HEAD -- "$coverage_script" \
    | grep -E '^[+-]' | grep -vE '^(\+\+\+|---)' | grep -i 'threshold' || true)"
  if [ -n "$threshold_changed" ]; then
    flag "coverage threshold line changed in $coverage_script (a human sets thresholds):" "$threshold_changed"
  fi
fi

removed_bar=""
while IFS= read -r protected_file; do
  [ -n "$protected_file" ] || continue
  part="$(git diff "$base"...HEAD -- "$protected_file" | grep -E '^-' | grep -vE '^---' || true)"
  if [ -n "$part" ]; then
    flag "lines removed from protected file $protected_file (a human edits these):" "$part"
  fi
done < <(printf '%s' "$protected" | jq -r '.[]' 2>/dev/null || true)

if [ "$fail" -ne 0 ]; then
  exit 1
fi

echo "quality-scan: clean"
