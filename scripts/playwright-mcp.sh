#!/usr/bin/env bash
# Launches the Playwright MCP on the Chromium this repo's e2e installs.
#
# @playwright/mcp defaults to the system `chrome` channel. This runner has no
# /opt/google/chrome and cannot sudo-install it, so every smoke walk fell back to
# a hand-written script on a different engine. Point the server at the pinned
# cache instead; `bun run test:e2e:install` keeps it present.
#
# Pinned version and --isolated: `@latest` changes behaviour between tickets,
# and a persistent profile leaks cookies/session state between actors and
# tickets, weakening the denial walk.
set -euo pipefail

version="${PLAYWRIGHT_MCP_VERSION:-0.0.49}"
exe="$(ls -d "${HOME}"/.cache/ms-playwright/chromium-*/chrome-linux*/chrome 2>/dev/null | sort -V | tail -1 || true)"

args=(--headless --isolated)
if [ -n "$exe" ]; then
  args+=(--executable-path "$exe")
fi

exec npx -y "@playwright/mcp@${version}" "${args[@]}"
