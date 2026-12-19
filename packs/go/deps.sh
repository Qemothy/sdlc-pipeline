#!/usr/bin/env bash
# Go dependency extractor. Contract: deps.sh <root> <base> <head>
set -euo pipefail
root="${1:?usage: deps.sh <root> <base> <head>}"
base="${2:?usage: deps.sh <root> <base> <head>}"
head="${3:?usage: deps.sh <root> <base> <head>}"
command -v jq >/dev/null 2>&1 || { echo "go-deps: jq is required" >&2; exit 2; }

parse_gomod() {
  awk '
    /^[[:space:]]*require[[:space:]]+\(/ { inblock=1; next }
    inblock && /^[[:space:]]*\)/ { inblock=0; next }
    inblock && NF >= 2 { print $1 "\t" $2; next }
    /^[[:space:]]*require[[:space:]]+[^(]/ && NF >= 3 { print $2 "\t" $3 }
  ' <<< "$1" | while IFS=$'\t' read -r mod ver; do
    [ -n "$mod" ] && [ -n "$ver" ] && printf '%s\t%s\n' "$mod" "$ver"
  done
}

changed="$(git -C "$root" diff --name-only "$base...$head" 2>/dev/null || true)"
manifests="$(printf '%s\n' "$changed" | grep -E '(^|/)go\.mod$' || true)"
locks="$(printf '%s\n' "$changed" | grep -E '(^|/)go\.sum$' || true)"

added='[]'; removed='[]'; upgraded='[]'
while IFS= read -r m; do
  [ -n "$m" ] || continue
  [ -f "$root/$m" ] || continue
  before="$(git -C "$root" show "$base:$m" 2>/dev/null || true)"
  after="$(cat "$root/$m")"
  old="$(parse_gomod "$before")"
  new="$(parse_gomod "$after")"
  old_json="$(printf '%s\n' "$old" | jq -R -s 'split("\n") | map(select(length>0) | split("\t") | {key:.[0], value:.[1]}) | from_entries')"
  new_json="$(printf '%s\n' "$new" | jq -R -s 'split("\n") | map(select(length>0) | split("\t") | {key:.[0], value:.[1]}) | from_entries')"
  added="$(jq -cn --argjson acc "$added" --arg m "$m" --argjson old "$old_json" --argjson new "$new_json" '
    reduce ($new | keys[]) as $k ($acc;
      if ($old | has($k)) then . else . + [{name:$k, manifest:$m, version:($new[$k] | tostring)}] end)
  ')"
  removed="$(jq -cn --argjson acc "$removed" --arg m "$m" --argjson old "$old_json" --argjson new "$new_json" '
    reduce ($old | keys[]) as $k ($acc;
      if ($new | has($k)) then . else . + [{name:$k, manifest:$m, version:($old[$k] | tostring)}] end)
  ')"
  upgraded="$(jq -cn --argjson acc "$upgraded" --arg m "$m" --argjson old "$old_json" --argjson new "$new_json" '
    reduce ($new | keys[]) as $k ($acc;
      if (($old | has($k)) and $old[$k] != $new[$k]) then
        . + [{name:$k, manifest:$m, from:($old[$k] | tostring), to:($new[$k] | tostring)}]
      else . end)
  ')"
done <<< "$manifests"

manifests_changed=false; [ -n "$manifests" ] && manifests_changed=true
lockfiles_changed=false; [ -n "$locks" ] && lockfiles_changed=true
jq -cn --argjson a "$added" --argjson r "$removed" --argjson u "$upgraded" \
  --argjson mc "$manifests_changed" --argjson lc "$lockfiles_changed" \
  '{added:$a, removed:$r, upgraded:$u, installHooks:[], manifestsChanged:$mc, lockfilesChanged:$lc}'
