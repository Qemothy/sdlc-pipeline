#!/usr/bin/env bash
# Local aggregate check for the pipeline repository itself. Mirrors CI.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S warning bin/sdlc scripts/*.sh conformance/run.sh tests/run.sh
  echo "shellcheck: ok"
else
  echo "shellcheck: skipped (not installed)" >&2
fi
bash -n bin/sdlc scripts/*.sh conformance/run.sh tests/run.sh
bash scripts/lint-skills.sh
bash scripts/doc-check.sh
bash scripts/check-rule-enforcers.sh
bash scripts/eval-run.sh evals
bash tests/run.sh
bash conformance/run.sh
echo "pipeline check: ok"
