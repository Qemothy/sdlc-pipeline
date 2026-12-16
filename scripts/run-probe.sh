#!/usr/bin/env bash
# Runs a probe and captures evidence. Exit 0 = held, 1 = broke, 2 = inconclusive.
# Usage: run-probe.sh <issue> <probe.sh>
set -euo pipefail

issue="${1:?usage: run-probe.sh <issue> <probe.sh>}"
probe="${2:?usage: run-probe.sh <issue> <probe.sh>}"
[ -f "$probe" ] || { echo "run-probe: no such probe $probe"; exit 2; }

out="${probe%.sh}.out"
res="${probe%.sh}.result.json"

set +e
bash "$probe" > "$out" 2>&1
code=$?
set -e

case "$code" in
  0) verdict="held" ;;
  1) verdict="broke" ;;
  *) verdict="inconclusive" ;;
esac

jq -n \
  --arg probe "$probe" \
  --arg command "bash $probe" \
  --arg out "$out" \
  --arg verdict "$verdict" \
  --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --argjson exit "$code" \
  '{probe:$probe, command:$command, exit:$exit, verdict:$verdict, at:$at, out:$out}' \
  > "$res"

echo "$verdict ($res)"
[ "$verdict" = "held" ]
