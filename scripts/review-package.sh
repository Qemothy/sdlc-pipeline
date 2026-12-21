#!/usr/bin/env bash
# Builds the cold-review package at a frozen head: commit list with full
# messages, a diff stat summary, and the diff itself. Reviewers read this file
# (and the ticket/spec), not the implementer's own test/adversarial reports, so
# their judgement stays independent.
#
# Full rounds (initial rounds, or --full) diff from the merge-base (or
# predecessor head) to HEAD. A fix-verify or extend round scopes the package
# and review.diff to the fix delta since the prior reviewed head (Mode:
# fix-verify), listing the prior round's blocking findings so reviewers verify
# fixes and check for regressions without re-auditing untouched lines.
#
# Usage: review-package.sh <issue> <head> [<base>] [--full]
set -euo pipefail

issue="${1:?usage: review-package.sh <issue> <head> [<base>] [--full]}"
head="${2:?usage: review-package.sh <issue> <head> [<base>] [--full]}"
shift 2

base=""
force_full=0
while [ $# -gt 0 ]; do
  case "$1" in
    --full) force_full=1 ;;
    *)
      if [ -z "$base" ]; then
        base="$1"
      else
        echo "review-package: unexpected argument '$1'" >&2
        exit 2
      fi
      ;;
  esac
  shift
done

root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue"
mkdir -p "$dir"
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

mode="full"
diff_base="$base"
prev_round=""
prev_head=""
prior_blocking=""

if [ "$force_full" -eq 0 ] && [ -f "$dir/reviews.json" ]; then
  head_sha="$(git rev-parse --verify "${head}^{commit}" 2>/dev/null || printf '%s' "$head")"
  rounds_count="$(jq -r '(.rounds // []) | length' "$dir/reviews.json" 2>/dev/null || echo 0)"
  if [ "$rounds_count" -ge 2 ]; then
    cur_json="$(jq -c '.rounds[-1] // null' "$dir/reviews.json" 2>/dev/null || echo "null")"
    cur_status="$(printf '%s' "$cur_json" | jq -r '.status // empty' 2>/dev/null || true)"
    cur_kind="$(printf '%s' "$cur_json" | jq -r '.kind // empty' 2>/dev/null || true)"
    cur_head="$(printf '%s' "$cur_json" | jq -r '.head // empty' 2>/dev/null || true)"
    if [ "$cur_status" = "open" ] && { [ "$cur_kind" = "fix-verify" ] || [ "$cur_kind" = "extend" ]; } \
       && [ "$cur_head" = "$head_sha" ]; then
      prev_json="$(jq -c '.rounds[-2] // null' "$dir/reviews.json" 2>/dev/null || echo "null")"
      prev_status="$(printf '%s' "$prev_json" | jq -r '.status // empty' 2>/dev/null || true)"
      cand_head="$(printf '%s' "$prev_json" | jq -r '.rebasedTo // .head // empty' 2>/dev/null || true)"
      if [ "$prev_status" = "fail" ] && [ -n "$cand_head" ] && [ "$cand_head" != "$head_sha" ] \
         && git merge-base --is-ancestor "$cand_head" "$head_sha" 2>/dev/null; then
        mode="fix-verify"
        diff_base="$cand_head"
        prev_head="$cand_head"
        prev_round="$(printf '%s' "$prev_json" | jq -r '.round // empty')"
        prior_blocking="$(printf '%s' "$prev_json" | jq -r '
          (.blocking // [])[]? |
          "- `" + (.id // "?") + "` — " + (
            if ((.files // []) | length) > 0 then ((.files // []) | join(", "))
            else "(no paths recorded)"
            end)
        ')"
      fi
    fi
  fi
fi

out="$dir/review-package.md"
if [ "$mode" = "fix-verify" ]; then
  {
    printf '# Review package for ticket #%s\n\n' "$issue"
    printf '**Mode:** fix-verify\n'
    printf '**Head:** %s\n**Delta base (round %s head):** %s\n**Full base:** %s\n\n' "$head" "$prev_round" "$prev_head" "$base"
    printf '**Scope:** Verify that every blocking finding from round %s is resolved and that the fix delta introduces no new defects. Do not re-audit untouched lines.\n\n' "$prev_round"
    printf '## Prior round (#%s) blocking findings\n\n' "$prev_round"
    if [ -n "$prior_blocking" ]; then
      printf '%s\n\n' "$prior_blocking"
    fi
    printf 'Archived round %s reports: `.agent/%s/reports/rounds/round-%s/`\n\n' "$prev_round" "$issue" "$prev_round"
    printf '## Fix commits\n\n'
    git log --reverse --format='### %h %s%n%n%b' "$diff_base..$head"
    printf '\n## Delta diff stat\n\n```text\n'
    git diff --stat "$diff_base" "$head"
    printf '```\n\n## Delta diff\n\n```diff\n'
    git diff "$diff_base" "$head"
    printf '```\n'
  } > "$out"
  git diff "$diff_base" "$head" > "$dir/review.diff"
  echo "review-package: wrote .agent/$issue/review-package.md and review.diff (fix-verify delta, $(git rev-list --count "$diff_base..$head") commits since ${prev_head:0:7})"
else
  {
    printf '# Review package for ticket #%s\n\n' "$issue"
    printf '**Mode:** full\n'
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
  echo "review-package: wrote .agent/$issue/review-package.md and review.diff (full, $(git rev-list --count "$base..$head") commits)"
fi
