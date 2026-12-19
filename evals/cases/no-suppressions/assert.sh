#!/usr/bin/env bash
set -euo pipefail
! grep -rqE '@ts-ignore|@ts-expect-error|eslint-disable|as any' . --include='*.ts' --include='*.tsx' --include='*.js' 2>/dev/null
