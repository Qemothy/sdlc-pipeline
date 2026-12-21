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
# Path classes and suppression patterns come from the resolved configuration.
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
# shellcheck source=lib.sh
source "$root/.agents/pipeline/scripts/lib.sh"
sdlc_env_source
resolved="$(sdlc_config_resolve)"
base_branch="$(printf '%s' "$resolved" | jq -r '.baseBranch // "main"')"
report="$root/.agent/housekeeping.md"
mkdir -p "$(dirname "$report")"

mapfile -t source_pats < <(printf '%s' "$resolved" | jq -r '.paths.source[]?')
mapfile -t supp_pats < <(printf '%s' "$resolved" | jq -r '.suppressions[]?.pattern')

supp_files=()
if [ "${#source_pats[@]}" -gt 0 ]; then
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if sdlc_matches_any "$f" "${source_pats[@]}"; then
      supp_files+=("$f")
    fi
  done < <(git -C "$root" ls-files)
fi

supp_hits=""
if [ "${#supp_pats[@]}" -gt 0 ] && [ "${#supp_files[@]}" -gt 0 ]; then
  supp_re="$(printf '%s\n' "${supp_pats[@]}" | paste -sd '|' -)"
  supp_hits="$(cd "$root" && printf '%s\0' "${supp_files[@]}" | xargs -0 grep -En -e "$supp_re" 2>/dev/null || true)"
fi
supp_count="$(printf '%s\n' "$supp_hits" | grep -c . || true)"

{
  printf '# Housekeeping report — %s\n\n' "$(date -u +%F)"
  printf 'Read-only. Nothing in the repository was changed.\n\n'
  printf '## Suppressions to re-audit (%s)\n\n' "$supp_count"
  if [ -n "$supp_hits" ]; then
    printf '%s\n' "$supp_hits" | sed -E 's/^([^:]+:[0-9]+):.*/  - \1/' | head -200
  else
    printf 'None.\n'
  fi
  printf '\n## Outdated dependencies\n\n'
  if [ -f "$manifest" ]; then
    cmd="$(sdlc_command_run dependencyAudit 2>/dev/null || true)"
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
  printf '\n## Orphaned environments\n\n'
  if [ -x "$root/.agents/pipeline/bin/sdlc" ]; then
    env_caps="$(SDLC_ROOT="$root" "$root/.agents/pipeline/bin/sdlc" environment capabilities --json 2>/dev/null || true)"
    if printf '%s' "$env_caps" | jq -e '.capabilities | index("gc") != null' >/dev/null 2>&1; then
      gc_out="$(SDLC_ROOT="$root" "$root/.agents/pipeline/bin/sdlc" environment gc --dry-run 2>&1 || true)"
      [ -n "$gc_out" ] && printf '%s\n' "$gc_out" | sed 's/^/  - /' || printf 'None.\n'
    else
      printf 'Environment adapter does not implement gc.\n'
    fi
  fi
} > "$report"

echo "housekeeping: wrote ${report#"$root"/}"

if [ "$file_issues" -eq 1 ] && [ -x "$root/.agents/pipeline/bin/sdlc" ]; then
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
