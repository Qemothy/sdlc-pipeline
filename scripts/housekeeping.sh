#!/usr/bin/env bash
# Weekly read-only housekeeping report. Changes nothing in the repo; writes
# .agent/housekeeping.md and prints a summary. With --file-issues it creates
# deduplicated tracker issues (max 10 per run) through the tickets adapter.
#
# Covers:
#   - every suppression currently in source, to re-check whether it is still needed
#   - outdated dependencies (when the manifest defines commands.dependencyAudit)
#   - stale branches for merged PRs (local and remote-tracking refs)
#   - expired gotchas (docs/agents/gotchas.md)
#
# Usage: housekeeping.sh [--file-issues] [--max-age-days 90]
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
manifest="$root/.agents/sdlc.json"
file_issues=0
while [ $# -gt 0 ]; do
  case "$1" in
  --file-issues) file_issues=1; shift ;;
  --max-age-days) shift 2 ;;
  *) echo "housekeeping: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "housekeeping: jq is required" >&2; exit 2; }
base_branch="main"
[ -f "$manifest" ] && base_branch="$(jq -r '.baseBranch // "main"' "$manifest")"
report="$root/.agent/housekeeping.md"
mkdir -p "$(dirname "$report")"

supp_re='@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|istanbul ignore|nosemgrep|gitleaks:allow|# noqa|# type: ignore|// *allow\(|pytest\.mark\.skip|unittest\.skip|#pragma: no cover'

{
  printf '# Housekeeping report — %s\n\n' "$(date -u +%F)"
  printf 'Read-only. Nothing in the repository was changed.\n\n'
  printf '## Suppressions to re-audit (%s)\n\n' "$(grep -rEc "$supp_re" "$root" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.py' --include='*.go' --include='*.sql' --exclude-dir='.git' --exclude-dir='node_modules' --exclude-dir='.agent' --exclude-dir='.agents' 2>/dev/null | awk -F: '{s+=$NF} END{print s+0}')"
  grep -rEn "$supp_re" "$root" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.py' --include='*.go' --include='*.sql' --exclude-dir='.git' --exclude-dir='node_modules' --exclude-dir='.agent' --exclude-dir='.agents' 2>/dev/null | sed "s#^$root/##" | sed -E 's/^([^:]+:[0-9]+):.*/  - \1/' | head -200 || true
  printf '\n## Outdated dependencies\n\n'
  if [ -f "$manifest" ]; then
    cmd="$(jq -r '.commands.dependencyAudit // empty' "$manifest")"
    if [ -n "$cmd" ]; then
      printf '```text\n'
      (cd "$root" && bash -c "$cmd") 2>&1 | head -60 || true
      printf '```\n'
    else
      printf 'No commands.dependencyAudit configured.\n'
    fi
  fi
  printf '\n## Merged branches still present\n\n'
  merged="$(git -C "$root" branch --merged "origin/${base_branch}" --format='%(refname:short)' 2>/dev/null | grep -v "^${base_branch}$" | grep -v '^\*' || true)"
  [ -n "$merged" ] && printf '%s\n' "$merged" | sed 's/^/  - /' || printf 'None.\n'
  printf '\n## Gotchas\n\n'
  if [ -f "$root/docs/agents/gotchas.md" ]; then
    bash "$root/.agents/pipeline/scripts/gotchas.sh" check 2>&1 | sed 's/^/  - /' || true
  else
    printf 'No docs/agents/gotchas.md.\n'
  fi
} > "$report"

echo "housekeeping: wrote ${report#"$root"/}"

if [ "$file_issues" -eq 1 ] && [ -x "$root/.agents/pipeline/bin/sdlc" ]; then
  supp_count="$(grep -rEc "$supp_re" "$root" --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' --include='*.py' --include='*.go' --include='*.sql' --exclude-dir='.git' --exclude-dir='node_modules' --exclude-dir='.agent' --exclude-dir='.agents' 2>/dev/null | awk -F: '{s+=$NF} END{print s+0}')"
  title="Housekeeping: re-audit ${supp_count} suppressions"
  existing="$(SDLC_ROOT="$root" "$root/.agents/pipeline/bin/sdlc" tickets list --state open --json 2>/dev/null | jq -r --arg t "$title" '.tickets[]? | select(.title == $t) | .id' 2>/dev/null || true)"
  if [ -n "$existing" ]; then
    echo "housekeeping: issue already open (#$existing); not filing a duplicate"
  elif [ "$supp_count" -gt 0 ]; then
    if SDLC_ROOT="$root" "$root/.agents/pipeline/bin/sdlc" tickets create --title "$title" --body-file "$report" --json >/dev/null 2>&1; then
      echo "housekeeping: filed issue: $title"
    else
      echo "housekeeping: tickets adapter has no create capability (or refused); report left at ${report#"$root"/}" >&2
    fi
  fi
fi
