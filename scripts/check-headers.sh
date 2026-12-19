#!/usr/bin/env bash
# Deterministic preview header and redirect check.
# Fetches headers for <url> and asserts the baseline: HSTS, nosniff,
# Referrer-Policy, Permissions-Policy, frame-ancestors in CSP, and that the
# http:// origin redirects to https://.
#
# Usage: check-headers.sh <url>
# Exit: 0 all present, 1 a header or redirect is missing, 2 usage/tooling.
set -euo pipefail

url="${1:-}"
[ -n "$url" ] || { echo "usage: check-headers.sh <url>" >&2; exit 2; }
[[ "$url" =~ ^https?:// ]] || { echo "check-headers: url must start with http(s)://" >&2; exit 2; }
command -v curl >/dev/null 2>&1 || { echo "check-headers: curl is required" >&2; exit 2; }

headers="$(curl -sS -D - -o /dev/null --max-time 30 "$url" 2>/dev/null || true)"
if [ -z "$headers" ]; then
  echo "check-headers: no response from $url" >&2
  exit 1
fi
lower="$(printf '%s' "$headers" | tr '[:upper:]' '[:lower:]')"
fail=0
require() {
  local name="$1" pattern="$2"
  if ! printf '%s' "$lower" | grep -qE "$pattern"; then
    echo "check-headers: missing $name" >&2
    fail=1
  else
    echo "ok: $name"
  fi
}
require "strict-transport-security" '^strict-transport-security:.*max-age=[0-9]{6,}'
require "x-content-type-options" '^x-content-type-options:[[:space:]]*nosniff'
require "referrer-policy" '^referrer-policy:'
require "permissions-policy" '^permissions-policy:'
require "frame-ancestors" '^content-security-policy:.*frame-ancestors'

if [[ "$url" == https://* ]]; then
  http_url="http://${url#https://}"
  redirect="$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 30 "$http_url" 2>/dev/null || true)"
  code="${redirect%% *}"
  target="${redirect#* }"
  if [[ "$code" =~ ^30[0-9]$ && "$target" == https://* ]]; then
    echo "ok: http->https redirect"
  else
    echo "check-headers: http:// origin does not redirect to https:// (got: $redirect)" >&2
    fail=1
  fi
fi

[ "$fail" -eq 0 ] || exit 1
echo "check-headers: clean"
