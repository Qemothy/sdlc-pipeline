#!/usr/bin/env bash
# Requests a fresh CI + preview run for a pull request through the ci adapter.
#
# CI and the preview trigger only on the provider's review-ready event (on
# GitHub `pull_request: ready_for_review`), so a push never starts or refreshes
# their checks. The ci adapter's `trigger` verb performs the provider-specific
# transition. This script only requests checks; handoff.sh remains the only
# writer of run.json status=ready.
#
# Usage: retrigger-ci.sh <pr-number>
set -euo pipefail

pr="${1:-}"
case "$pr" in
  '' | *[!0-9]*) echo "retrigger: usage: retrigger-ci.sh <pr-number>" >&2; exit 2 ;;
esac
if [ "$pr" -le 0 ]; then
  echo "retrigger: pr must be a positive integer (got '$pr')" >&2
  exit 2
fi

root="${SDLC_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || (cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd))}"
# shellcheck source=lib.sh
source "$root/.agents/pipeline/scripts/lib.sh"

if ! sdlc_dispatch ci trigger "$pr"; then
  echo "retrigger: ci trigger failed for PR #$pr; CI and the preview may not have started" >&2
  exit 1
fi

echo "retrigger: PR #$pr triggered at $(git rev-parse --short HEAD 2>/dev/null || echo HEAD)"
