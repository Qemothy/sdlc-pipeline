#!/usr/bin/env bash
# Summarizes recorded evidence commands per ticket: count, failures, and
# elapsed wall-clock per command. Token accounting is opt-in via
# .agent/<issue>/evidence/tokens.jsonl (one {stage,tokens} object per line).
#
# Usage: cost-report.sh <issue>
set -euo pipefail

issue="${1:?usage: cost-report.sh <issue>}"
root="$(git rev-parse --show-toplevel)"
dir="$root/.agent/$issue/evidence"
manifest="$dir/manifest.jsonl"
if [ ! -f "$manifest" ]; then
  echo "cost-report: no evidence manifest for #$issue"
  exit 0
fi
printf 'Evidence runs for #%s:\n' "$issue"
jq -rs '
  group_by(.slug)
  | map({
      slug: .[0].slug,
      runs: length,
      failures: (map(select(.exit != 0)) | length),
      lastExit: .[-1].exit,
      lastHead: (.[-1].head[0:7])
    })
  | .[]
  | "  \(.slug): runs=\(.runs) failures=\(.failures) lastExit=\(.lastExit) head=\(.lastHead)"
' "$manifest"
if [ -f "$dir/tokens.jsonl" ]; then
  printf 'Token use by stage:\n'
  jq -rs 'group_by(.stage) | map({stage: .[0].stage, tokens: (map(.tokens) | add)}) | .[] | "  \(.stage): \(.tokens)"' "$dir/tokens.jsonl"
fi
