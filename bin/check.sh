#!/usr/bin/env bash
# Local aggregate check for the pipeline repository itself. Mirrors CI.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
shellcheck_files=(bin/sdlc scripts/*.sh conformance/run.sh tests/run.sh packs/node/deps.sh packs/go/deps.sh)
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S warning "${shellcheck_files[@]}"
  echo "shellcheck: ok"
elif [ "${SDLC_SKIP_SHELLCHECK:-}" = "1" ]; then
  echo "shellcheck: skipped (SDLC_SKIP_SHELLCHECK=1)" >&2
else
  echo "shellcheck: not installed; it is required to match CI (install shellcheck or set SDLC_SKIP_SHELLCHECK=1)" >&2
  exit 1
fi
bash -n bin/sdlc scripts/*.sh conformance/run.sh tests/run.sh packs/node/deps.sh packs/go/deps.sh
python3 - "$root" <<'PY'
import ast
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
files = [
    root / "checks" / "_common.py",
    root / "checks" / "quality-floor",
    root / "checks" / "security-scan",
    root / "checks" / "ui-values",
    root / "checks" / "dep-guard",
    root / "packs" / "python" / "deps.sh",
    root / "packs" / "rust" / "deps.sh",
]
for path in files:
    ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
print("python syntax: ok")
PY
bash scripts/check-portability.sh "$root"
bash scripts/lint-skills.sh
bash scripts/doc-check.sh
bash scripts/check-rule-enforcers.sh
bash scripts/eval-run.sh evals
bash tests/run.sh
bash conformance/run.sh
echo "pipeline check: ok"
