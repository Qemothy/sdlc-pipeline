#!/usr/bin/env bash
# Doc and reference drift check for the pipeline repository.
# Flags backticked `.agents/pipeline/...` and `skills/<name>/...` references
# that do not exist on disk. Placeholders (<...>, {{...}}, *) are skipped.
#
# Usage: doc-check.sh [root]
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
fail=0
while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  file="${hit%%:*}"
  rest="${hit#*:}"
  ref="${rest#*:}"
  ref="${ref#\`}"
  ref="${ref%\`}"
  ref="${ref%% *}"
  case "$ref" in
  *'<'* | *'{{'* | *'*'* | *'...'* | *.md#* | *'|'* | *','* | *'…'*) continue ;;
  esac
  ref="${ref%.}"
  case "$ref" in
  .agents/pipeline/*) rel="${ref#.agents/pipeline/}" ;;
  skills/*) rel="$ref" ;;
  *) continue ;;
  esac
  if [ ! -e "$root/$rel" ]; then
    echo "doc-check: $file references missing path $ref" >&2
    fail=1
  fi
done < <(grep -rnoE '`(\.agents/pipeline/[A-Za-z0-9._/-]+|skills/[A-Za-z0-9._/-]+)`' "$root/skills" "$root/contracts" "$root/templates" "$root/README.md" 2>/dev/null || true)

# The portable pipeline must not carry consumer-specific identifiers or one
# project's domain vocabulary.
leaks="$(grep -rnE 'antidotum|Qemothy|org-misty|patient-band|PESEL|NIP|\bpatient\b|\bdesk\b|\bstaff\b|\bsuperuser\b|\bclinic\b|Foundation|§6\.2|/api/health|national-id|test:e2e:install' \
  "$root/skills" "$root/contracts" "$root/templates" "$root/agents" "$root/scripts" "$root/bin" \
  --exclude=doc-check.sh 2>/dev/null || true)"
if [ -n "$leaks" ]; then
  printf 'doc-check: consumer-specific identifiers leaked into the portable pipeline:\n%s\n' "$leaks" >&2
  fail=1
fi

[ "$fail" -eq 0 ] || exit 1
echo "doc-check: ok"
