#!/usr/bin/env bash
# Fixture conformance harness: proves the dispatcher, manifest checks, agent
# rendering, plan guards, and fail-closed adapter resolution without a provider.
set -euo pipefail

pipeline="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init -q
git -C "$tmp" config user.email conformance@example.test
git -C "$tmp" config user.name Conformance
mkdir -p "$tmp/.agents" "$tmp/docs/agents" "$tmp/.opencode"
ln -s "$pipeline" "$tmp/.agents/pipeline"
cp -a "$pipeline/conformance/fixtures/adapters" "$tmp/.agents/adapters"
cp "$pipeline/templates/sdlc.example.json" "$tmp/.agents/sdlc.json"
cp "$pipeline/templates/docs/agents/ticket-template.md" "$tmp/docs/agents/ticket-template.md"
# The example manifest names `bun`; stub it so conformance does not depend on the host PATH.
stubbin="$tmp/.stubbin"; mkdir -p "$stubbin"
printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
export PATH="$stubbin:$PATH"

sdlc="$tmp/.agents/pipeline/bin/sdlc"
export SDLC_ROOT="$tmp"

fail=0
expect_ok() {
  local desc="$1"; shift
  if ! "$@" >/dev/null 2>&1; then
    echo "FAIL: $desc" >&2
    "$@" || true
    fail=1
  else
    echo "ok: $desc"
  fi
}
expect_fail() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL: $desc (expected failure)" >&2
    fail=1
  else
    echo "ok: $desc (failed closed)"
  fi
}

expect_ok "version" "$sdlc" version
expect_ok "config get" "$sdlc" config get .profile web-app
expect_ok "render agents" "$sdlc" render-agents
expect_ok "render agents drift check" "$sdlc" render-agents --check
expect_ok "doctor" "$sdlc" doctor
expect_ok "adapter test" "$sdlc" adapter test

out="$("$sdlc" tickets view 12 --json)"
printf '%s' "$out" | jq -e '.id == "12" and .state == "open"' >/dev/null || { echo "FAIL: tickets payload" >&2; fail=1; }
out="$("$sdlc" codehost pr view 7 --json)"
printf '%s' "$out" | jq -e '.number == 7 and .state == "open"' >/dev/null || { echo "FAIL: codehost payload" >&2; fail=1; }
out="$("$sdlc" ci checks 7 --json)"
printf '%s' "$out" | jq -e '.checks | length == 3' >/dev/null || { echo "FAIL: ci payload" >&2; fail=1; }
out="$("$sdlc" environment url 7 --json)"
printf '%s' "$out" | jq -e '.url | startswith("https://")' >/dev/null || { echo "FAIL: environment payload" >&2; fail=1; }

cat > "$tmp/plan-ok.json" <<'JSON'
{"batch":["1","2"],"nodes":[{"id":"1","action":"run"},{"id":"2","action":"run"}],"edges":[{"from":"1","to":"2"}],"order":["1","2"],"rationale":"fixture"}
JSON
expect_ok "validate plan" bash "$pipeline/scripts/validate-batch-plan.sh" "$tmp/plan-ok.json" || true

cat > "$tmp/plan-cycle.json" <<'JSON'
{"batch":["1","2"],"nodes":[{"id":"1"},{"id":"2"}],"edges":[{"from":"1","to":"2"},{"from":"2","to":"1"}],"order":["1","2"]}
JSON
expect_fail "refuse cyclic plan" bash "$pipeline/scripts/validate-batch-plan.sh" "$tmp/plan-cycle.json"

rm "$tmp/.agents/adapters/environment"
expect_fail "missing adapter fails closed" "$sdlc" doctor
expect_fail "missing adapter dispatch fails closed" "$sdlc" environment url 7 --json

if [ "$fail" -ne 0 ]; then
  echo "conformance: FAILED" >&2
  exit 1
fi
echo "conformance: ok"
