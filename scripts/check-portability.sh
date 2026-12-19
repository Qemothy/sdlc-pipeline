#!/usr/bin/env bash
# Portability lint: stack-independent core scripts must not hardcode source
# file extensions or language toolchain names. Paths and patterns belong in
# config/core-defaults.json or packs/<name>/pack.json; a deliberate bridge
# line may carry the marker `portability-allow`.
#
# Usage: check-portability.sh [root]
set -euo pipefail
root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

ext_re='\.(ts|tsx|js|jsx|mjs|cjs|py|go|rs|rb|java|kt|php|cs|vue|svelte|astro|html|css|scss|sql)\b'
tool_re='\b(bun|npm|pnpm|yarn|vitest|jest|pytest|ruff|mypy|golangci-lint|manage\.py|package\.json|pyproject\.toml|Cargo\.toml|go\.mod)\b'
marker='portability-allow'

files=()
[ -f "$root/bin/sdlc" ] && files+=("$root/bin/sdlc")
if [ -d "$root/scripts" ]; then
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    files+=("$f")
  done < <(find "$root/scripts" -maxdepth 1 -type f -name '*.sh' ! -name 'check-portability.sh' | sort)
fi
if [ -d "$root/checks" ]; then
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    files+=("$f")
  done < <(find "$root/checks" -maxdepth 1 -type f ! -name '_common.py' | sort)
fi

fail=0
for f in "${files[@]}"; do
  rel="${f#"$root"/}"
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    line="${hit%%:*}"
    content="${hit#*:}"
    case "$content" in
      *"$marker"*) continue ;;
    esac
    echo "portability: hardcoded stack detail in $rel:$line" >&2
    fail=1
  done < <(grep -nE -e "$ext_re" -e "$tool_re" "$f" 2>/dev/null || true)
done

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "portability: ok"
