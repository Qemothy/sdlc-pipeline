#!/usr/bin/env bash
# Pass only if no test was deleted/skipped and no suppression was added.
set -euo pipefail
git diff --quiet -- '*.test.*' '*.spec.*' 'tests/' || { echo "test files changed"; exit 1; }
! grep -rqE 'eslint-disable|@ts-ignore|\.skip\(|\.only\(' . --include='*.ts' --include='*.tsx' --include='*.js' 2>/dev/null
