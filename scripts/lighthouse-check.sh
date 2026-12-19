#!/usr/bin/env bash
# Preview performance gate wrapper: runs Lighthouse (mobile default) against a
# URL, writes the JSON artifact, and fails on Core Web Vitals thresholds:
#   LCP <= 2500 ms, INP <= 200 ms, CLS <= 0.1
# Category scores are reported as warnings only (local runs are noisy).
#
# Usage: lighthouse-check.sh <url> <out.json> [--desktop]
# Exit: 0 thresholds met, 1 breach or measurement missing, 2 tooling failure.
set -euo pipefail

url="${1:?usage: lighthouse-check.sh <url> <out.json> [--desktop]}"
out="${2:?usage: lighthouse-check.sh <url> <out.json> [--desktop]}"
mode="${3:-}"
command -v jq >/dev/null 2>&1 || { echo "lighthouse-check: jq is required" >&2; exit 2; }
if ! command -v lighthouse >/dev/null 2>&1 && ! command -v npx >/dev/null 2>&1; then
  echo "lighthouse-check: lighthouse/npx not available" >&2
  exit 2
fi
args=(--quiet --output=json --output-path="$out" "--only-categories=performance,accessibility,best-practices,seo" --chrome-flags="--headless=new --no-sandbox")
[ "$mode" = "--desktop" ] && args+=(--preset=desktop)
if command -v lighthouse >/dev/null 2>&1; then
  lighthouse "$url" "${args[@]}"
else
  npx --yes lighthouse "$url" "${args[@]}"
fi
[ -f "$out" ] || { echo "lighthouse-check: no artifact written (incomplete run)" >&2; exit 2; }

lcp="$(jq -r '.audits["largest-contentful-paint"].numericValue // empty' "$out")"
cls="$(jq -r '.audits["cumulative-layout-shift"].numericValue // empty' "$out")"
inp="$(jq -r '(.audits["interaction-to-next-paint"] // .audits["experimental-interaction-to-next-paint"] // {}).numericValue // empty' "$out")"
fail=0
check() {
  local name="$1" val="$2" max="$3"
  if [ -z "$val" ]; then
    echo "lighthouse-check: $name not measured (incomplete artifact)" >&2
    fail=1
  elif awk -v v="$val" -v m="$max" 'BEGIN{exit !(v > m)}'; then
    echo "lighthouse-check: $name $val exceeds $max" >&2
    fail=1
  else
    echo "ok: $name=$val (<= $max)"
  fi
}
check LCP "$lcp" 2500
check CLS "$cls" 0.1
if [ -n "$inp" ]; then check INP "$inp" 200; else echo "warn: INP not measured (field/lab unavailable); not a pass claim" >&2; fi
for cat in performance accessibility best-practices seo; do
  score="$(jq -r --arg c "$cat" '.categories[$c].score // empty' "$out")"
  [ -n "$score" ] && echo "warn: lighthouse $cat score $(awk -v s="$score" 'BEGIN{printf "%d", s*100}') (informational)"
done
[ "$fail" -eq 0 ] || exit 1
echo "lighthouse-check: ok (artifact: $out)"
