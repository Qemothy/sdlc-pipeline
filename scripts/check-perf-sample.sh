#!/usr/bin/env bash
# Validates a preview performance sample artifact against the benchmark
# contract: >= 5 runs alternating A/B, median for both arms, spread, the named
# limiter, and a verdict of improved|regressed|unchanged|inconclusive.
#
# Usage: check-perf-sample.sh <artifact.json>
# Exit: 0 valid, 1 invalid, 2 usage/tooling.
set -euo pipefail

file="${1:-}"
[ -n "$file" ] || { echo "usage: check-perf-sample.sh <artifact.json>" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "check-perf-sample: jq is required" >&2; exit 2; }
if [ ! -f "$file" ]; then
  echo "check-perf-sample: missing $file" >&2
  exit 1
fi
if ! jq empty "$file" 2>/dev/null; then
  echo "check-perf-sample: $file is not valid JSON" >&2
  exit 1
fi

jq -e '
  def num: type == "number";
  (.metric | type == "string" and length > 0)
  and (.limiter | type == "string" and length > 0)
  and (.verdict | IN("improved","regressed","unchanged","inconclusive"))
  and (.runs | type == "array" and length >= 5)
  and (all(.runs[]; (.arm == "A" or .arm == "B") and (.value | num) and (.run | num)))
  and (([.runs[] | select(.arm == "A")] | length) >= 2)
  and (([.runs[] | select(.arm == "B")] | length) >= 2)
  and ([.runs[].arm] | . != sort)
  and (.baseline.median | num)
  and (.candidate.median | num)
  and (.baseline.min | num) and (.baseline.max | num)
  and (.candidate.min | num) and (.candidate.max | num)
  and (.baseline.min <= .baseline.median and .baseline.median <= .baseline.max)
  and (.candidate.min <= .candidate.median and .candidate.median <= .candidate.max)
' "$file" >/dev/null || {
  echo "check-perf-sample: $file violates the sample contract (5+ alternating A/B runs, medians, min/max, named limiter, verdict)" >&2
  exit 1
}
echo "check-perf-sample: ok"
