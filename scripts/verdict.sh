#!/usr/bin/env bash
# Overrides a probe verdict after human/agent interpretation.
# Usage: verdict.sh <result.json> held|broke|inconclusive [note]
set -euo pipefail

res="${1:?usage: verdict.sh <result.json> <verdict> [note]}"
verdict="${2:?usage: verdict.sh <result.json> <verdict> [note]}"
note="${3:-}"

case "$verdict" in
  held|broke|inconclusive) ;;
  *) echo "verdict: must be held, broke or inconclusive"; exit 2 ;;
esac

tmp="$(mktemp)"
jq --arg v "$verdict" --arg n "$note" '. + {verdict:$v, note:$n}' "$res" > "$tmp"
mv "$tmp" "$res"
echo "verdict: $verdict ($res)"
