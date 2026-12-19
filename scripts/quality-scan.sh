#!/usr/bin/env bash
# Floor scan: flags what this diff adds or removes that lowers the quality bar.
# The agent's own check stamp is not evidence of this; handoff re-runs it.
#
# Usage: quality-scan.sh <base-ref>
#        (no argument: merge-base with origin/<baseBranch>)
#
# Exit: 0 clean, 1 a bar-lowering change was found, 2 tooling failure.
#
# Findings print <rule> <file>:<line> only — never the matched text, so a
# secret next to a `gitleaks:allow` line cannot leak into logs or evidence.
#
# Covered moves:
#   - suppressions, skipped or focused tests, stubs, empty catches added to source
#   - tests that sleep instead of waiting on a condition
#   - assertions removed from a test file that still exists
#   - test files deleted (renames count as delete + add, so a moved test is seen)
#   - exceptions added to the dependency audit allowlist
#   - any line about a coverage threshold changed
#   - any line removed from protected files (AGENTS.md, required-checks ruleset)
#   - an agent changing its own rules (.agents/**, .github/**, .opencode/**)
#   - visual snapshot baselines changed without a human
#   - destructive migration statements (DROP/RENAME/SET NOT NULL/non-concurrent index)
#   - (optional) strict TypeScript patterns when .quality.strictTypeScript is true
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
manifest="$root/.agents/sdlc.json"

if ! command -v jq >/dev/null 2>&1; then
  echo "quality-scan: jq is required (refusing to guess manifest defaults)" >&2
  exit 2
fi
if ! command -v git >/dev/null 2>&1; then
  echo "quality-scan: git is required" >&2
  exit 2
fi

cfg() {
  local path="$1" default="$2"
  if [ -f "$manifest" ]; then
    local out
    if ! out="$(jq -r --arg p "$path" --arg d "$default" '
      ($p | ltrimstr(".") | split(".")) as $path
      | (try getpath($path) catch null) as $v
      | if $v == null then $d
        elif ($v | type) == "string" then $v
        else ($v | tojson) end
    ' "$manifest")"; then
      echo "quality-scan: cannot read $manifest (invalid JSON?)" >&2
      exit 2
    fi
    printf '%s\n' "$out"
  else
    printf '%s\n' "$default"
  fi
}

base_branch="$(cfg ".baseBranch" "main")"
allowlist_file="$(cfg ".quality.allowlistFile" "scripts/audit-allowlist.json")"
coverage_script="$(cfg ".quality.coverageScript" "scripts/coverage-changed.ts")"
protected="$(cfg ".quality.protectedFiles" '["AGENTS.md",".github/rulesets/main.json"]')"
strict_ts="$(cfg ".quality.strictTypeScript" "false")"
agent_paths="$(cfg ".quality.agentProtectedPaths" '[".agents/**",".github/**",".opencode/**"]')"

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

source_globs=('*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.cjs' '*.vue' '*.svelte' '*.astro'
  '*.sql' '*.py' '*.go' '*.rs' '*.rb' '*.java' '*.kt' '*.php' '*.cs' '*.sh' '*.css' '*.scss')
test_globs=('*.test.*' '*.spec.*' 'tests/**' 'test/**' 'e2e/**')

suppress='@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|istanbul ignore|nosemgrep|gitleaks:allow|# noqa|# type: ignore|\.skip\(|\.only\(|\.todo\(|\bxit\(|\bxdescribe\(|\bas any\b|// *allow\(|pytest\.mark\.skip|unittest\.skip|#pragma: no cover'
stub='throw new Error\([^)]*Not implemented|raise NotImplementedError|catch[[:space:]]*(\([^)]*\))?[[:space:]]*\{[[:space:]]*\}'
sleep_re='(^|[^[:alnum:]_])(sleep|waitForTimeout)\(|time\.Sleep\(|Thread\.sleep\('
assert_re='expect\(|assert[A-Za-z]*\(|\bassert\b|\.should\b|pytest\.raises|unittest\.assert'

fail=0

# added_locations <globs...>: prints "<file>\t<line>\t<content>" for added lines.
added_locations() {
  git diff --unified=0 "$base"...HEAD -- "$@" | awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / {
      if (match($0, /\+[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0
      next
    }
    /^\+/ && !/^\+\+\+/ { printf "%s\t%s\t%s\n", file, line, substr($0, 2); line++; next }
  '
}

flag_rule() {
  local rule="$1" hits="$2"
  [ -n "$hits" ] || return 0
  fail=1
  printf '%s\n' "$hits" | while IFS=$'\t' read -r file line _; do
    [ -n "$file" ] || continue
    printf 'quality-scan: %s %s:%s\n' "$rule" "$file" "$line"
  done
}

added_src="$(added_locations "${source_globs[@]}")"
if [ -z "$added_src" ] && ! git diff --quiet "$base"...HEAD -- "${source_globs[@]}"; then
  # Diff is non-empty but produced no added lines: nothing to flag.
  :
fi

# 1. Forbidden patterns added to source.
flag_rule "forbidden-pattern" "$(printf '%s\n' "$added_src" | grep -E "$suppress|$stub" || true)"

# 2. New sleep/waitForTimeout in tests (wait on a condition instead).
added_tests="$(added_locations "${test_globs[@]}")"
flag_rule "sleep-in-test" "$(printf '%s\n' "$added_tests" | grep -E "$sleep_re" || true)"

# 3. Assertions removed from a test file that still exists.
if git diff --quiet "$base"...HEAD -- "${test_globs[@]}"; then
  removed_asserts=""
else
  removed_asserts="$(git diff --unified=0 "$base"...HEAD -- "${test_globs[@]}" | awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / {
      if (match($0, /-[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0
      next
    }
    /^-/ && !/^---/ { printf "%s\t%s\t%s\n", file, line, substr($0, 2); line++; next }
  ' | grep -E "$assert_re" || true)"
  existing_removed=""
  while IFS=$'\t' read -r file line _; do
    [ -n "$file" ] || continue
    [ -f "$root/$file" ] || continue
    existing_removed+="$file"$'\t'"$line"$'\t'$'\n'
  done <<< "$(printf '%s\n' "$removed_asserts" | sed 's/\t[^\t]*$/\t/')"
  flag_rule "assertion-removed" "$existing_removed"
fi

# 4. Deleted test files.
deleted_tests="$(git diff --no-renames --name-only --diff-filter=D "$base"...HEAD \
  | grep -E '(\.(test|spec)\.[cm]?[jt]sx?$|(^|/)test_[^/]+\.py$|(^|/)[^/]+_test\.(py|go)$|(^|/)tests?/)' || true)"
if [ -n "$deleted_tests" ]; then
  fail=1
  printf '%s\n' "$deleted_tests" | while IFS= read -r p; do
    printf 'quality-scan: test-deleted %s:1\n' "$p"
  done
fi

# 5. Dependency audit allowlist additions.
if [ -n "$allowlist_file" ] && [ "$allowlist_file" != "null" ]; then
  flag_rule "allowlist-added" "$(added_locations "$allowlist_file")"
fi

# 6. Coverage threshold lines changed.
if [ -n "$coverage_script" ] && [ "$coverage_script" != "null" ]; then
  changed_threshold="$(git diff --unified=0 "$base"...HEAD -- "$coverage_script" \
    | awk '
      /^\+\+\+ b\// { file = substr($0, 7); next }
      /^@@ / {
        if (match($0, /\+[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0
        next
      }
      /^[+-]/ && !/^(\+\+\+|---)/ {
        if (tolower($0) ~ /threshold/) printf "%s\t%s\t%s\n", file, line, substr($0, 2)
        if ($0 ~ /^\+/) line++
      }
    ' || true)"
  flag_rule "coverage-threshold-changed" "$changed_threshold"
fi

# 7. Lines removed from protected files.
while IFS= read -r protected_file; do
  [ -n "$protected_file" ] || continue
  removed="$(git diff --unified=0 "$base"...HEAD -- "$protected_file" | awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / {
      if (match($0, /-[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0
      next
    }
    /^-/ && !/^---/ { printf "%s\t%s\t%s\n", file, line, substr($0, 2); line++; next }
  ' || true)"
  flag_rule "protected-file-edited" "$removed"
done < <(printf '%s' "$protected" | jq -r '.[]')

# 8. Agent-editable paths: an agent must not change its own rules.
while IFS= read -r pattern; do
  [ -n "$pattern" ] || continue
  paths="$(git diff --name-only "$base"...HEAD -- "$pattern" || true)"
  if [ -n "$paths" ]; then
    fail=1
    printf '%s\n' "$paths" | while IFS= read -r p; do
      printf 'quality-scan: agent-config-changed %s:1\n' "$p"
    done
  fi
done < <(printf '%s' "$agent_paths" | jq -r '.[]')

# 9. Visual baseline changes need a human.
baselines="$(git diff --name-only "$base"...HEAD | grep -E '(^|/)(__screenshots__|snapshots)/|\.snap$|baselines?/.*\.png$' || true)"
if [ -n "$baselines" ]; then
  fail=1
  printf '%s\n' "$baselines" | while IFS= read -r p; do
    printf 'quality-scan: visual-baseline-changed %s:1\n' "$p"
  done
fi

# 10. Destructive migration statements.
migration_globs=('*.sql' 'migrations/**' '*migration*' '*/migrations/**')
added_migrations="$(added_locations "${migration_globs[@]}" | grep -iE 'DROP[[:space:]]+(TABLE|COLUMN)|RENAME[[:space:]]+(COLUMN|TO)|SET[[:space:]]+NOT[[:space:]]+NULL' || true)"
flag_rule "destructive-migration" "$added_migrations"
non_concurrent="$(added_locations "${migration_globs[@]}" | grep -iE 'CREATE[[:space:]]+(UNIQUE[[:space:]]+)?INDEX' | grep -vi 'CONCURRENTLY' || true)"
flag_rule "non-concurrent-index" "$non_concurrent"

# 11. Optional strict TypeScript checks.
if [ "$strict_ts" = "true" ]; then
  ts_added="$(printf '%s\n' "$added_src" | grep -E '\.(ts|tsx)$' || true)"
  flag_rule "ts-type-assertion" "$(printf '%s\n' "$ts_added" | grep -E '[^A-Za-z0-9_]as[[:space:]]+[A-Z][A-Za-z0-9_<>,. ]*[;,)=]?[[:space:]]*$|[^A-Za-z0-9_]as[[:space:]]+[A-Za-z_][A-Za-z0-9_<>,.]*' | grep -v 'as const' || true)"
  flag_rule "ts-non-null-assertion" "$(printf '%s\n' "$ts_added" | grep -E '[A-Za-z0-9_\)\]]![[:space:]]*[.\[(]' || true)"
  flag_rule "ts-console" "$(printf '%s\n' "$ts_added" | grep -E '(^|[^A-Za-z0-9_])console\.(log|debug|info)\(' || true)"
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi

echo "quality-scan: clean"
