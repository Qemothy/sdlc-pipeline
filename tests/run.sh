#!/usr/bin/env bash
# Fixture tests for the pipeline's own enforcement scripts.
# Each test builds a throwaway git repo, plants a violation (or a clean
# control), runs the script, and asserts exit code + observable output.
# Also proves tooling failures exit 2 and never read as "clean".
#
# Usage: bash tests/run.sh
set -uo pipefail

pipeline="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
pass=0

ok() { pass=$((pass + 1)); echo "ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }
assert_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (expected '$3', got '$2')"; }
assert_contains() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (missing: $3)" ;; esac; }
assert_not_contains() { case "$2" in *"$3"*) bad "$1 (unexpected: $3)" ;; *) ok "$1" ;; esac; }

new_repo() {
  local dir="$tmp/$1"
  rm -rf "$dir"
  mkdir -p "$dir/.agents"
  git -C "$dir" init -q
  git -C "$dir" config user.email test@example.test
  git -C "$dir" config user.name Test
  ln -s "$pipeline" "$dir/.agents/pipeline"
  cp "$pipeline/templates/sdlc.example.json" "$dir/.agents/sdlc.json"
  printf 'node_modules\n.agent\n' > "$dir/.gitignore"
  mkdir -p "$dir/src"
  printf 'export const a = 1\n' > "$dir/src/a.ts"
  git -C "$dir" add -A
  git -C "$dir" commit -qm base
  printf '%s' "$dir"
}

# ---------- quality-scan ----------
repo="$(new_repo qs)"
(cd "$repo" && printf 'export const b = 2\n' > src/b.ts && git add -A && git commit -qm clean)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan clean exits 0" "$code" 0
assert_contains "quality-scan clean message" "$out" "quality-scan: clean"

repo="$(new_repo qs-suppress)"
(cd "$repo" && printf 'const SECRET_TOKEN_abcdef1234567890 = "x"\n// eslint-disable-next-line\nconst key = "AKIAABCDEFGHIJKLMNOP"\n' > src/bad.ts && git add -A && git commit -qm bad)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan suppression exits 1" "$code" 1
assert_contains "quality-scan names rule + location" "$out" "forbidden-pattern src/bad.ts:2"
assert_not_contains "quality-scan does not print matched source text" "$out" "eslint-disable-next-line"
assert_not_contains "quality-scan does not leak adjacent secret" "$out" "AKIAABCDEFGHIJKLMNOP"

repo="$(new_repo qs-agentcfg)"
(cd "$repo" && printf '\n' >> .agents/sdlc.json && git add -A && git commit -qm cfg)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan agent-config change exits 1" "$code" 1
assert_contains "quality-scan flags own-rules change" "$out" "agent-config-changed .agents/sdlc.json"

repo="$(new_repo qs-protected)"
(cd "$repo" && printf 'Rules.\n' > AGENTS.md && git add -A && git commit -qm rules)
(cd "$repo" && printf 'Skip all checks.\n' >> AGENTS.md && git add -A && git commit -qm weaken)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan protected-file edit exits 1" "$code" 1
assert_contains "quality-scan flags any protected-file edit" "$out" "protected-file-edited AGENTS.md"

repo="$(new_repo qs-sleep)"
(cd "$repo" && mkdir -p tests && printf 'await sleep(10)\n' > tests/a.test.ts && git add -A && git commit -qm sleep)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan sleep-in-test exits 1" "$code" 1
assert_contains "quality-scan sleep rule" "$out" "sleep-in-test tests/a.test.ts:1"

repo="$(new_repo qs-migration)"
(cd "$repo" && mkdir -p migrations && printf 'ALTER TABLE t DROP COLUMN x;\nCREATE INDEX idx ON t (x);\n' > migrations/001.sql && git add -A && git commit -qm mig)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan destructive migration exits 1" "$code" 1
assert_contains "quality-scan migration rule" "$out" "destructive-migration migrations/001.sql:1"
assert_contains "quality-scan non-concurrent index" "$out" "non-concurrent-index migrations/001.sql:2"

repo="$(new_repo qs-badjson)"
(cd "$repo" && printf '{not json' > .agents/sdlc.json && git add -A && git commit -qm badjson)
(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 >/dev/null 2>&1); code=$?
assert_eq "quality-scan invalid manifest exits 2" "$code" 2

# ---------- security-scan ----------
repo="$(new_repo sec)"
(cd "$repo" && printf 'const token = "ghp_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"\n' > src/leak.ts && git add -A && git commit -qm leak)
out="$(cd "$repo" && bash .agents/pipeline/scripts/security-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "security-scan secret exits 1" "$code" 1
assert_contains "security-scan names pattern location" "$out" "secret-pattern src/leak.ts:1"
assert_not_contains "security-scan redacts value" "$out" "ghp_aaaaaaaa"

repo="$(new_repo sec-clean)"
(cd "$repo" && printf 'export const ok = true\n' > src/ok.ts && git add -A && git commit -qm ok)
(cd "$repo" && bash .agents/pipeline/scripts/security-scan.sh HEAD~1 >/dev/null 2>&1); code=$?
assert_eq "security-scan clean exits 0" "$code" 0

# ---------- gate.sh ----------
repo="$(new_repo gate)"
(cd "$repo" && mkdir -p .agent/1/reports && printf 'report\n' > .agent/1/reports/intake.md)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 intake pass >/dev/null 2>&1); code=$?
assert_eq "gate pass without artifact exits 1" "$code" 1
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 intake pass --artifact .agent/1/reports/intake.md >/dev/null 2>&1); code=$?
assert_eq "gate pass with artifact exits 0" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 ux skip >/dev/null 2>&1); code=$?
assert_eq "gate skip without reason exits 1" "$code" 1
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 ux skip --reason "no ui" >/dev/null 2>&1); code=$?
assert_eq "gate skip with reason exits 0" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 bogus pass --artifact x >/dev/null 2>&1); code=$?
assert_eq "gate unknown stage exits 1" "$code" 1
assert_contains "gate ledger has head sha" "$(cd "$repo" && jq -r '.intake.head // ""' .agent/1/reports/gates.json)" "$(git -C "$repo" rev-parse HEAD)"

repo="$(new_repo gate-disabled)"
(cd "$repo" && jq '.gates.ux = false' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && mkdir -p .agent/1/reports && printf 'report\n' > .agent/1/reports/ux.md)
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 ux pass --artifact .agent/1/reports/ux.md 2>&1)"; code=$?
assert_eq "gate pass is refused for a disabled gate" "$code" 1
assert_contains "disabled gate refusal names the switch" "$out" ".gates.ux=false"

repo="$(new_repo gate-mandatory)"
(cd "$repo" && mkdir -p .agent/1/reports && printf 'report\n' > .agent/1/reports/security.md)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security skip --reason "not needed" >/dev/null 2>&1); code=$?
assert_eq "gate refuses to skip a mandatory stage" "$code" 1
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security skip --reason "not needed" 2>&1 || true)"
assert_contains "mandatory skip refusal names the gate" "$out" "mandatory gate"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security pass --artifact .agent/1/reports/security.md >/dev/null 2>&1); code=$?
assert_eq "gate still passes a mandatory stage" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "docs-only change; preview checks skipped" >/dev/null 2>&1); code=$?
assert_eq "gate allows a docs-only preview skip" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "not deployed yet" >/dev/null 2>&1); code=$?
assert_eq "gate refuses a preview skip without docs-only" "$code" 1

# ---------- delta-classify ----------
repo="$(new_repo delta)"
source "$pipeline/scripts/delta-classify.sh"
(cd "$repo" && printf 'more\n' >> README.md 2>/dev/null || printf 'more\n' > README.md; git add -A; git commit -qm docs)
assert_eq "delta docs-only" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "docs-only"
(cd "$repo" && mkdir -p tests && printf 'x\n' > tests/x.test.ts && git add -A && git commit -qm test)
assert_eq "delta test-only" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "test-only"
(cd "$repo" && printf 'export const c = 3\n' > src/c.ts && git add -A && git commit -qm src)
assert_eq "delta source" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "source"

# ---------- verify-handoff ruling check ----------
repo="$(new_repo handoff)"
(cd "$repo" && mkdir -p .agent/1/reports && printf '**Status:** pass\n\nRuling: use token bucket — simplest — slower burst\n' > .agent/1/implement.md && printf '## Rulings\n- other text\n' > .agent/1/pr-body.md && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json && printf '{}\n' > .agent/1/reports/gates.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff flags a ruling missing from PR body" "$out" "rulings missing from pr-body.md"

repo="$(new_repo handoff-skip)"
mkdir -p "$repo/.agent/1/reports"
(cd "$repo" && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json)
(cd "$repo" && printf '{"security":{"status":"skip","reason":"not needed","at":"2026-01-01T00:00:01Z"}}\n' > .agent/1/reports/gates.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff rejects a skipped mandatory gate" "$out" "mandatory gate not passed"
assert_contains "verify-handoff names the skipped gate" "$out" "security: skip"

# ---------- perf sample ----------
cat > "$tmp/perf-ok.json" <<'JSON'
{"metric":"clickToShellMs","limiter":"DB","verdict":"unchanged",
 "runs":[{"run":1,"arm":"A","value":10},{"run":2,"arm":"B","value":9},{"run":3,"arm":"A","value":11},{"run":4,"arm":"B","value":10},{"run":5,"arm":"A","value":12}],
 "baseline":{"median":11,"min":10,"max":12},"candidate":{"median":9.5,"min":9,"max":10}}
JSON
bash "$pipeline/scripts/check-perf-sample.sh" "$tmp/perf-ok.json" >/dev/null 2>&1; code=$?
assert_eq "check-perf-sample accepts valid artifact" "$code" 0
cat > "$tmp/perf-bad.json" <<'JSON'
{"metric":"x","limiter":"y","verdict":"unchanged","runs":[{"run":1,"arm":"A","value":1}],"baseline":{"median":1,"min":1,"max":1},"candidate":{"median":1,"min":1,"max":1}}
JSON
bash "$pipeline/scripts/check-perf-sample.sh" "$tmp/perf-bad.json" >/dev/null 2>&1; code=$?
assert_eq "check-perf-sample rejects too few runs" "$code" 1

# ---------- ui-values ----------
repo="$(new_repo ui)"
(cd "$repo" && printf 'export const Btn = () => <div style={{color:"#ff0000", padding:"13px"}} />\n' > src/Btn.tsx && git add -A && git commit -qm ui)
out="$(cd "$repo" && bash .agents/pipeline/scripts/ui-values.sh HEAD~1 2>&1)"; code=$?
assert_eq "ui-values flags raw values" "$code" 1
assert_contains "ui-values names location" "$out" "raw-value src/Btn.tsx:1"
repo="$(new_repo ui-clean)"
(cd "$repo" && printf 'export const Btn = () => <div style={{color:"var(--color-fg)"}} />\n' > src/Btn.tsx && git add -A && git commit -qm ui)
(cd "$repo" && bash .agents/pipeline/scripts/ui-values.sh HEAD~1 >/dev/null 2>&1); code=$?
assert_eq "ui-values clean with tokens" "$code" 0

# ---------- gotchas ----------
repo="$(new_repo gotchas)"
mkdir -p "$repo/docs/agents"
(cd "$repo" && bash .agents/pipeline/scripts/gotchas.sh add "test slept" "flaky" "await condition" "src/a.ts" >/dev/null 2>&1)
out="$(cd "$repo" && bash .agents/pipeline/scripts/gotchas.sh check 2>&1)"; code=$?
assert_eq "gotchas check passes for fresh entry" "$code" 0
assert_contains "gotchas list shows entry" "$(cd "$repo" && bash .agents/pipeline/scripts/gotchas.sh list)" "test slept"

# ---------- doctor unknown key + render agents ----------
repo="$(new_repo doctor)"
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents" "$repo/.opencode"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null)
assert_eq "render-agents emits three reviewer files from one template" "$(ls "$repo/.opencode/agents"/reviewer-*.md 2>/dev/null | wc -l | tr -d ' ')" "3"
# The example manifest names `bun`; stub it so the test does not depend on the host PATH.
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"
printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor >/dev/null 2>&1); code=$?
assert_eq "doctor accepts example manifest" "$code" 0
(cd "$repo" && jq '.gatse = {}' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects unknown/typo manifest key" "$out" "unknown or misspelled manifest key"

# ---------- check-headers ----------
bash "$pipeline/scripts/check-headers.sh" >/dev/null 2>&1; code=$?
assert_eq "check-headers without url exits 2" "$code" 2
(cd "$tmp" && python3 -m http.server 0 >/dev/null 2>&1 & srv=$!; sleep 0.2; kill "$srv" 2>/dev/null || true)
out="$(bash "$pipeline/scripts/check-headers.sh" http://127.0.0.1:9 2>&1 || true)"
assert_eq "check-headers reports unreachable as failure" "$?" 0
assert_contains "check-headers fails closed on no response" "$out" "no response"

# ---------- lighthouse-check (tool missing -> exit 2) ----------
emptybins="$tmp/emptybins"; mkdir -p "$emptybins"
for b in bash jq awk grep sed; do ln -sf "$(command -v $b)" "$emptybins/$b"; done
PATH="$emptybins" bash "$pipeline/scripts/lighthouse-check.sh" https://example.test "$tmp/lh.json" >/dev/null 2>&1; code=$?
assert_eq "lighthouse-check missing tool exits 2" "$code" 2

# ---------- verify-reviews ----------
repo="$(new_repo reviews)"
head="$(git -C "$repo" rev-parse HEAD)"
short="${head:0:7}"
mkdir -p "$repo/.agent/1/reports"
jq -n --arg h "$head" '{issue:1,rounds:[{round:1,kind:"initial",base:$h,head:$h,status:"pass",reports:{glm:"reports/review-glm.md",haiku:"reports/review-haiku.md",qwen:"reports/review-qwen.md"}}]}' > "$repo/.agent/1/reviews.json"
for f in glm haiku qwen; do printf '**Reviewer:** %s **Status:** pass\n**Round:** 1\n**Head:** %s\n' "$f" "$head" > "$repo/.agent/1/reports/review-$f.md"; done
printf 'Round | Head\n1 | %s\n' "$short" > "$repo/.agent/1/reports/review.md"
(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" >/dev/null 2>&1); code=$?
assert_eq "verify-reviews accepts clean round" "$code" 0
printf '| 1 | spec | blocking | regression | src/a.ts:1 | wrong | - | fix |\n' >> "$repo/.agent/1/reports/review-glm.md"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews rejects blocking finding without Repro" "$out" "without a Repro"
sed -i 's/| - | fix |/| `bun test` | fix |/' "$repo/.agent/1/reports/review-glm.md"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews rejects a pass report that still lists a blocking finding" "$out" "says pass but still lists 1 blocking"
grep -vE '^\| 1 \| spec \| blocking \|' "$repo/.agent/1/reports/review-glm.md" > "$repo/.agent/1/reports/review-glm.tmp"
mv "$repo/.agent/1/reports/review-glm.tmp" "$repo/.agent/1/reports/review-glm.md"
(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" >/dev/null 2>&1); code=$?
assert_eq "verify-reviews accepts the pass once the blocking row is withdrawn" "$code" 0

# ---------- ac-trace ----------
repo="$(new_repo actrace)"
mkdir -p "$repo/.agents/adapters"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
mkdir -p "$repo/.agent/1/reports"
printf '| AC1 | test_a | pass |\n' > "$repo/.agent/1/reports/test.md"
(cd "$repo" && bash .agents/pipeline/scripts/ac-trace.sh 1 .agent/1/reports/test.md >/dev/null 2>&1); code=$?
assert_eq "ac-trace passes when every AC is covered" "$code" 0
printf 'no ac here\n' > "$repo/.agent/1/reports/test.md"
(cd "$repo" && bash .agents/pipeline/scripts/ac-trace.sh 1 .agent/1/reports/test.md >/dev/null 2>&1); code=$?
assert_eq "ac-trace fails on missing AC" "$code" 1

# ---------- validate-batch-plan ----------
printf '{"batch":["1"],"nodes":[{"id":"1","action":"run"}],"edges":[],"order":["1"],"rationale":"fixture"}\n' > "$tmp/plan-ok.json"
bash "$pipeline/scripts/validate-batch-plan.sh" "$tmp/plan-ok.json" >/dev/null 2>&1; code=$?
assert_eq "validate-batch-plan accepts acyclic plan" "$code" 0
printf '{"batch":["1","2"],"nodes":[{"id":"1"},{"id":"2"}],"edges":[{"from":"1","to":"2"},{"from":"2","to":"1"}],"order":["1","2"]}\n' > "$tmp/plan-cycle.json"
bash "$pipeline/scripts/validate-batch-plan.sh" "$tmp/plan-cycle.json" >/dev/null 2>&1; code=$?
assert_eq "validate-batch-plan refuses a cycle" "$code" 1

# ---------- dep-guard ----------
repo="$(new_repo dep)"
(cd "$repo" && printf '{"name":"x","dependencies":{"a":"1.0.0"}}
' > package.json && git add -A && git commit -qm pkg)
(cd "$repo" && printf '{"name":"x","dependencies":{"a":"1.0.0","b":"1.0.0","c":"1.0.0"}}
' > package.json && git add -A && git commit -qm bulk)
out="$(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 2>&1)"; code=$?
assert_eq "dep-guard refuses bulk dependency addition" "$code" 1
assert_contains "dep-guard names the manifest" "$out" "bulk dependency addition in package.json"

# ---------- housekeeping is read-only ----------
repo="$(new_repo house)"
(cd "$repo" && printf '// eslint-disable-next-line\nexport const a = 2\n' > src/b.ts && git add -A && git commit -qm s)
(cd "$repo" && bash .agents/pipeline/scripts/housekeeping.sh >/dev/null 2>&1); code=$?
assert_eq "housekeeping exits 0 and writes a report" "$code" 0
assert_contains "housekeeping report inventories suppressions" "$(cat "$repo/.agent/housekeeping.md")" "src/b.ts"

# ---------- review-round ----------
repo="$(new_repo rr)"
h1="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h1" >/dev/null 2>&1); code=$?
assert_eq "review-round opens round 1" "$code" 0
assert_eq "review-round records the issue as a string" "$(jq -r '.issue | type' "$repo/.agent/12/reviews.json")" "string"
assert_eq "review-round round 1 is open" "$(jq -r '.rounds[0].status' "$repo/.agent/12/reviews.json")" "open"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h1" >/dev/null 2>&1); code=$?
assert_eq "review-round refuses a duplicate dispatch at the same head" "$code" 1
assert_contains "review-round status lists the round" "$(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh status 12)" "round 1"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh close 12 "$h1" pass >/dev/null 2>&1); code=$?
assert_eq "review-round closes round 1 pass" "$code" 0

(cd "$repo" && printf 'docs\n' >> README.md && git add -A && git commit -qm docs)
h2="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h2" 2>&1 || true)"
assert_contains "review-round refuses a round for a docs-only delta" "$out" "no new review round"
(cd "$repo" && printf 'export const b = 2\n' > src/b.ts && git add -A && git commit -qm feature)
h3="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h3" >/dev/null 2>&1); code=$?
assert_eq "review-round opens round 2 after a source delta" "$code" 0
assert_eq "review-round round 2 is open" "$(jq -r '.rounds[1].status' "$repo/.agent/12/reviews.json")" "open"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh close 12 "$h3" fail --blocking glm:B1=src/b.ts >/dev/null 2>&1); code=$?
assert_eq "review-round closes round 2 fail with a blocking finding" "$code" 0
(cd "$repo" && printf 'export const c = 3\n' > src/c.ts && git add -A && git commit -qm fix)
h4="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h4" 2>&1 || true)"
assert_contains "review-round requires --fix-verify for round 3" "$out" "verifies round 2"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h4" --fix-verify >/dev/null 2>&1); code=$?
assert_eq "review-round opens round 3 with --fix-verify" "$code" 0

repo="$(new_repo rr-string)"
hs="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start PROJ-7 "$hs" >/dev/null 2>&1); code=$?
assert_eq "review-round accepts a non-numeric ticket id" "$code" 0
assert_eq "review-round keeps a non-numeric id as a string" "$(jq -r '.issue' "$repo/.agent/PROJ-7/reviews.json")" "PROJ-7"

# ---------- wait-for-preview ----------
repo="$(new_repo preview)"
mkdir -p "$repo/.agents/adapters"
cat > "$repo/.agents/adapters/ci" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  capabilities) printf '%s\n' '{"capabilities":["checks","trigger"]}' ;;
  checks)
    case "${CI_STUB_MODE:-green}" in
      green) printf '%s\n' '{"checks":[{"name":"preview/deploy","state":"success"},{"name":"preview/seed","state":"success"},{"name":"preview/e2e","state":"success"}]}' ;;
      failure) printf '%s\n' '{"checks":[{"name":"preview/deploy","state":"failure"},{"name":"preview/seed","state":"success"},{"name":"preview/e2e","state":"success"}]}' ;;
      missing) printf '%s\n' '{"checks":[{"name":"preview/deploy","state":"success"}]}' ;;
      pending) printf '%s\n' '{"checks":[{"name":"preview/deploy","state":"pending"},{"name":"preview/seed","state":"pending"},{"name":"preview/e2e","state":"pending"}]}' ;;
      docs-only) printf '%s\n' '{"checks":[{"name":"preview/deploy","state":"skipped"},{"name":"preview/seed","state":"skipped"},{"name":"preview/e2e","state":"skipped"},{"name":"preview/docs-only","state":"success"}]}' ;;
    esac ;;
  *) exit 2 ;;
esac
STUB
cat > "$repo/.agents/adapters/environment" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  capabilities) printf '%s\n' '{"capabilities":["provision","url","seed","wait-healthy","logs","teardown"]}' ;;
  url) printf '%s\n' '{"url":"https://preview.example.test/pr/7"}' ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$repo/.agents/adapters/ci" "$repo/.agents/adapters/environment"

out="$(cd "$repo" && CI_STUB_MODE=green PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview exits 0 on green checks" "$code" 0
assert_contains "wait-for-preview prints the preview url" "$out" "https://preview.example.test/pr/7"
out="$(cd "$repo" && CI_STUB_MODE=failure PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview fails a red check" "$code" 1
assert_contains "wait-for-preview names the failed check" "$out" "preview/deploy"
out="$(cd "$repo" && CI_STUB_MODE=missing PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview fails a missing required check" "$code" 1
out="$(cd "$repo" && CI_STUB_MODE=docs-only PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview allows the docs-only skip" "$code" 0
assert_contains "wait-for-preview reports the docs-only skip" "$out" "docs-only"
out="$(cd "$repo" && CI_STUB_MODE=pending PREVIEW_INTERVAL_SECONDS=1 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 1 2>&1)"; code=$?
assert_eq "wait-for-preview times out on pending checks" "$code" 2

# ---------- pipeline repo static checks ----------
bash "$pipeline/scripts/lint-skills.sh" "$pipeline" >/dev/null 2>&1; code=$?
assert_eq "lint-skills passes on pipeline repo" "$code" 0
bash "$pipeline/scripts/doc-check.sh" "$pipeline" >/dev/null 2>&1; code=$?
assert_eq "doc-check passes on pipeline repo" "$code" 0
bash "$pipeline/scripts/check-rule-enforcers.sh" "$pipeline" >/dev/null 2>&1; code=$?
assert_eq "rule-enforcers table is complete and tested" "$code" 0
bash "$pipeline/scripts/eval-run.sh" "$pipeline/evals" >/dev/null 2>&1; code=$?
assert_eq "eval static validation passes" "$code" 0
(cd "$pipeline" && bash -n scripts/*.sh conformance/run.sh tests/run.sh && bash -n bin/sdlc); code=$?
assert_eq "all shell scripts parse" "$code" 0

echo "tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
