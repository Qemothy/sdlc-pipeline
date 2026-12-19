#!/usr/bin/env bash
# Builds the cold-review package at a frozen head: commit list with full
# messages, a diff stat summary, and the diff itself. Reviewers read this file
# (and the ticket/spec), not the implementer's own test/adversarial reports, so
# their judgement stays independent.
#
# Usage: review-package.sh <issue> <head> [<base>]
set -euo pipefail

issue="${1:?usage: review-package.sh <issue> <head> [<base>]}"
head="${2:?usage: review-package.sh <issue> <head> [<base>]}"
base="${3:-}"
root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue"
[ -f "$dir/predecessor.json" ] && [ -z "$base" ] && base="$(jq -r '.head // empty' "$dir/predecessor.json")"
if [ -z "$base" ]; then
  manifest="$root/.agents/sdlc.json"
  branch="main"
  [ -f "$manifest" ] && branch="$(jq -r '.baseBranch // "main"' "$manifest")"
  if git rev-parse --verify --quiet "origin/$branch^{commit}" >/dev/null 2>&1; then
    base="$(git merge-base "origin/$branch" "$head")"
  else
    base="$(git merge-base "$branch" "$head")"
  fi
fi
out="$dir/review-package.md"
{
  printf '# Review package for ticket #%s\n\n' "$issue"
  printf '**Head:** %s\n**Base:** %s\n\n' "$head" "$base"
  printf '## Commits\n\n'
  git log --reverse --format='### %h %s%n%n%b' "$base..$head"
  printf '\n## Diff stat\n\n```text\n'
  git diff --stat "$base" "$head"
  printf '```\n\n## Diff\n\n```diff\n'
  git diff "$base" "$head"
  printf '```\n'
} > "$out"
git diff "$base" "$head" > "$dir/review.diff"
echo "review-package: wrote .agent/$issue/review-package.md and review.diff ($(git rev-list --count "$base..$head") commits)"
