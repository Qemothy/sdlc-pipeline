#!/usr/bin/env bash
# Node dependency extractor. Contract: deps.sh <root> <base> <head>
# Prints one JSON object: {added, removed, upgraded, installHooks,
# manifestsChanged, lockfilesChanged}.
set -euo pipefail
root="${1:?usage: deps.sh <root> <base> <head>}"
base="${2:?usage: deps.sh <root> <base> <head>}"
head="${3:?usage: deps.sh <root> <base> <head>}"
command -v jq >/dev/null 2>&1 || { echo "node-deps: jq is required" >&2; exit 2; }

manifests="$(git -C "$root" diff --name-only "$base...$head" -- 'package.json' '*/package.json' 'apps/*/package.json' 'packages/*/package.json' 2>/dev/null | grep -v 'package-lock' || true)"
lockfiles="$(git -C "$root" diff --name-only "$base...$head" -- 'package-lock.json' '*/package-lock.json' 'yarn.lock' '*/yarn.lock' 'pnpm-lock.yaml' '*/pnpm-lock.yaml' 'bun.lock' '*/bun.lock' 'bun.lockb' '*/bun.lockb' 2>/dev/null || true)"

added='[]'
removed='[]'
upgraded='[]'
hooks='[]'

while IFS= read -r m; do
  [ -n "$m" ] || continue
  [ -f "$root/$m" ] || continue
  before="$(git -C "$root" show "$base:$m" 2>/dev/null || echo '{}')"
  after="$(cat "$root/$m")"
  for section in dependencies devDependencies optionalDependencies; do
    added="$(jq -cn --argjson acc "$added" --argjson a "$before" --argjson b "$after" --arg s "$section" --arg m "$m" '
      reduce (($b[$s] // {}) | keys[]) as $k ($acc;
        if (($a[$s] // {}) | has($k)) then .
        else . + [{name:$k, manifest:$m, version:(($b[$s][$k]) | tostring)}] end)
    ')"
    removed="$(jq -cn --argjson acc "$removed" --argjson a "$before" --argjson b "$after" --arg s "$section" --arg m "$m" '
      reduce (($a[$s] // {}) | keys[]) as $k ($acc;
        if (($b[$s] // {}) | has($k)) then .
        else . + [{name:$k, manifest:$m, version:(($a[$s][$k]) | tostring)}] end)
    ')"
    upgraded="$(jq -cn --argjson acc "$upgraded" --argjson a "$before" --argjson b "$after" --arg s "$section" --arg m "$m" '
      reduce (($b[$s] // {}) | keys[]) as $k ($acc;
        if ((($a[$s] // {}) | has($k)) and (($a[$s][$k] // "") != ($b[$s][$k] // ""))) then
          . + [{name:$k, manifest:$m, from:(($a[$s][$k]) | tostring), to:(($b[$s][$k]) | tostring)}]
        else . end)
    ')"
  done
done <<< "$manifests"

while IFS=$'\t' read -r m name; do
  [ -n "$m" ] && [ -n "$name" ] || continue
  hooks_out="$(cd "$root" && jq -r '.scripts // {} | keys[] | select(test("^(pre|post)?install$|^prepare$"))' "node_modules/$name/package.json" 2>/dev/null || true)"
  if [ -n "$hooks_out" ]; then
    hooks="$(jq -c --arg n "$name" --arg m "$m" --arg h "$(printf '%s' "$hooks_out" | tr '\n' ' ' | sed 's/ $//')" '. + [{name:$n, manifest:$m, hooks:($h | split(" "))}]' <<< "$hooks")"
  fi
done < <(jq -r '.[] | [.manifest, .name] | @tsv' <<< "$added")

manifests_changed=false
[ -n "$manifests" ] && manifests_changed=true
lockfiles_changed=false
[ -n "$lockfiles" ] && lockfiles_changed=true

jq -cn \
  --argjson added "$added" \
  --argjson removed "$removed" \
  --argjson upgraded "$upgraded" \
  --argjson installHooks "$hooks" \
  --argjson manifestsChanged "$manifests_changed" \
  --argjson lockfilesChanged "$lockfiles_changed" \
  '{added:$added, removed:$removed, upgraded:$upgraded, installHooks:$installHooks, manifestsChanged:$manifestsChanged, lockfilesChanged:$lockfilesChanged}'
