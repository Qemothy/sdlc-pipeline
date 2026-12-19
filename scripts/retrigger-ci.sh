#!/usr/bin/env bash
# Requests a fresh CI + preview run for a pull request through the ci adapter.
#
# The adapter declares its trigger model in `ci capabilities --json`
# (`triggerModel`: on-push | on-ready | manual, default on-ready). This script
# only invokes the adapter's `trigger` verb; the adapter owns the provider
# transition (on-ready may toggle draft<->ready; on-push requests a rerun/run;
# manual follows its documented manual path). handoff.sh remains the only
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

caps_json="$(sdlc_dispatch ci capabilities --json 2>/dev/null || true)"
trigger_model="on-ready"
if printf '%s' "$caps_json" | jq -e 'type == "object"' >/dev/null 2>&1; then
  trigger_model="$(printf '%s' "$caps_json" | jq -r '.triggerModel // "on-ready"')"
fi
case "$trigger_model" in
  on-push | on-ready | manual) ;;
  *)
    echo "retrigger: ci adapter declared unknown triggerModel '$trigger_model' (on-push|on-ready|manual)" >&2
    exit 2
    ;;
esac

if ! sdlc_dispatch ci trigger "$pr"; then
  echo "retrigger: ci trigger failed for PR #$pr; CI and the preview may not have started" >&2
  exit 1
fi

echo "retrigger: PR #$pr triggered at $(git rev-parse --short HEAD 2>/dev/null || echo HEAD) (triggerModel=$trigger_model)"
