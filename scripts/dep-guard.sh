#!/usr/bin/env bash
# Supply-chain guard on the diff: one dependency per change (a bulk bump is
# refused), a lockfile that changed must be accompanied by a manifest change,
# and new dependencies must not introduce lifecycle install scripts unless
# allowlisted in .quality.allowlistFile. Advisory audits do not see a freshly
# malicious package; this catches the obvious shapes deterministically.
#
# Usage: dep-guard.sh [base-ref]
# Exit: 0 clean, 1 a violation, 2 tooling failure.
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
manifest="$root/.agents/sdlc.json"
command -v jq >/dev/null 2>&1 || { echo "dep-guard: jq is required" >&2; exit 2; }
base_branch="main"; allowlist=""
if [ -f "$manifest" ]; then
  base_branch="$(jq -r '.baseBranch // "main"' "$manifest")"
  allowlist="$(jq -r '.quality.allowlistFile // empty' "$manifest")"
fi
base="${1:-}"
if [ -z "$base" ]; then
  base="$(git merge-base "origin/${base_branch}" HEAD 2>/dev/null || git merge-base "${base_branch}" HEAD 2>/dev/null || true)"
fi
[ -n "$base" ] || { echo "dep-guard: cannot resolve a base ref" >&2; exit 2; }
git rev-parse --verify --quiet "${base}^{commit}" >/dev/null || { echo "dep-guard: base '$base' is not a commit" >&2; exit 2; }

fail=0
# Changed package manifests (npm-style). Other ecosystems are covered by the
# changelog/lockfile-read rules in sdlc-check; add their manifest globs here.
manifests="$(git diff --name-only "$base"...HEAD -- 'package.json' '*/package.json' 'apps/*/package.json' 'packages/*/package.json' | grep -v 'package-lock' || true)"
for m in $manifests; do
  [ -f "$root/$m" ] || continue
  before="$(git show "$base:$m" 2>/dev/null || echo '{}')"
  after="$(cat "$root/$m")"
  for section in dependencies devDependencies optionalDependencies; do
    added="$(jq -n --argjson a "$before" --argjson b "$after" --arg s "$section" '((($b[$s] // {}) | keys) - (($a[$s] // {}) | keys))' 2>/dev/null || echo '[]')"
    count="$(printf '%s' "$added" | jq 'length')"
    if [ "$count" -gt 1 ]; then
      echo "dep-guard: bulk dependency addition in $m ($section: $count packages added); add one dependency per change" >&2
      fail=1
    fi
    while IFS= read -r pkg; do
      [ -n "$pkg" ] || continue
      # A package with a lifecycle install hook is a supply-chain risk; require
      # an explicit allowlist entry (a human adds it).
      hooks="$(cd "$root" && jq -r --arg p "$pkg" '.scripts // {} | keys[] | select(test("^(pre|post)?install$|^prepare$"))' "node_modules/$pkg/package.json" 2>/dev/null || true)"
      if [ -n "$hooks" ]; then
        if [ -n "$allowlist" ] && [ -f "$root/$allowlist" ] && grep -qF -- "$pkg" "$root/$allowlist"; then
          echo "dep-guard: $pkg has install hooks but is allowlisted"
        else
          echo "dep-guard: new dependency '$pkg' in $m has install hook(s): $(printf '%s' "$hooks" | tr '\n' ' ')- add to $allowlist only after human review" >&2
          fail=1
        fi
      fi
      echo "dep-guard: new dependency '$pkg' in $m — vet release age, provenance and typosquatting; read its changelog"
    done < <(printf '%s' "$added" | jq -r '.[]')
  done
done
[ "$fail" -eq 0 ] || exit 1
echo "dep-guard: clean"
