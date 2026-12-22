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
  git -C "$dir" init -q -b main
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
(cd "$repo" && mkdir -p .agent/1/reports && printf 'report\n' > .agent/1/reports/intake.md)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 intake skip --reason "not needed" >/dev/null 2>&1); code=$?
assert_eq "gate refuses to skip a mandatory stage" "$code" 1
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 intake skip --reason "not needed" 2>&1 || true)"
assert_contains "mandatory skip refusal names the gate" "$out" "mandatory gate"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 intake pass --artifact .agent/1/reports/intake.md >/dev/null 2>&1); code=$?
assert_eq "gate still passes a mandatory stage" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security skip --reason "no routes, auth, PII, secrets, uploads, or webhooks" >/dev/null 2>&1); code=$?
assert_eq "gate allows a reasoned skip for the non-mandatory default security audit" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "docs-only change; preview checks skipped" >/dev/null 2>&1); code=$?
assert_eq "gate allows a docs-only preview skip" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "backend-only change; no UI" >/dev/null 2>&1); code=$?
assert_eq "gate allows a reasoned preview skip" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip >/dev/null 2>&1); code=$?
assert_eq "gate refuses a preview skip without a reason" "$code" 1

repo="$(new_repo gate-mandatory-audit)"
(cd "$repo" && jq '.audits = [{"id":"security","skill":"sdlc-security","blocking":true,"mandatory":true}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && mkdir -p .agent/1/reports && printf 'report\n' > .agent/1/reports/security.md)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security skip --reason "not needed" >/dev/null 2>&1); code=$?
assert_eq "gate refuses to skip an explicitly mandatory audit" "$code" 1
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security skip --reason "not needed" 2>&1 || true)"
assert_contains "mandatory audit skip refusal names the gate" "$out" "mandatory gate"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security pass --artifact .agent/1/reports/security.md >/dev/null 2>&1); code=$?
assert_eq "gate passes an explicitly mandatory audit" "$code" 0

# ---------- delta-classify ----------
repo="$(new_repo delta)"
source "$pipeline/scripts/delta-classify.sh"
(cd "$repo" && printf 'more\n' >> README.md 2>/dev/null || printf 'more\n' > README.md; git add -A; git commit -qm docs)
assert_eq "delta docs-only" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "docs-only"
(cd "$repo" && mkdir -p tests && printf 'x\n' > tests/x.test.ts && git add -A && git commit -qm test)
assert_eq "delta test-only" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "test-only"
(cd "$repo" && printf 'export const c = 3\n' > src/c.ts && git add -A && git commit -qm src)
assert_eq "delta source" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "source"

# ---------- verify-handoff mandatory skip check ----------

repo="$(new_repo handoff-skip)"
mkdir -p "$repo/.agent/1/reports"
(cd "$repo" && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json)
(cd "$repo" && printf '{"intake":{"status":"skip","reason":"not needed","at":"2026-01-01T00:00:01Z"}}\n' > .agent/1/reports/gates.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff rejects a skipped mandatory gate" "$out" "mandatory gate not passed"
assert_contains "verify-handoff names the skipped gate" "$out" "intake: skip"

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
# Renamed legacy agent files are flagged by --check and removed by render-agents
printf 'legacy\n' > "$repo/.opencode/agents/orchestrator.md"
printf 'legacy\n' > "$repo/.opencode/agents/planner.md"
out="$(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents --check 2>&1)"; code=$?
assert_eq "render-agents --check flags legacy agent files" "$code" 1
assert_contains "render-agents --check names legacy orchestrator file" "$out" "orchestrator.md"
out="$(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents 2>&1)"; code=$?
assert_eq "render-agents removes legacy agent files and exits 0" "$code" 0
assert_eq "render-agents removes legacy orchestrator agent" "$( [ -f "$repo/.opencode/agents/orchestrator.md" ] && echo yes || echo no )" "no"
assert_eq "render-agents removes legacy planner agent" "$( [ -f "$repo/.opencode/agents/planner.md" ] && echo yes || echo no )" "no"
# The example manifest names `bun`; stub it so the test does not depend on the host PATH.
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"
printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor >/dev/null 2>&1); code=$?
assert_eq "doctor accepts example manifest" "$code" 0
(cd "$repo" && jq '.gatse = {}' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects unknown/typo manifest key" "$out" "unknown or misspelled manifest key"
(cd "$repo" && jq 'del(.gatse) | .models.bogus = "x"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects unknown nested manifest key" "$out" "unknown or misspelled manifest key"
(cd "$repo" && jq 'del(.gatse) | del(.models.bogus)' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)

# doctor validates opencode.json skills entry when present and probes models with --probe-models
printf '{"skills":[]}\n' > "$repo/opencode.json"
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects opencode.json missing pipeline skills" "$out" "opencode.json must list"
printf '{"skills":[".agents/pipeline/skills"]}\n' > "$repo/opencode.json"
(cd "$repo" && jq '.models.stageWorker = "openrouter/test/worker" | .models.arbiter = "openrouter/test/arbiter"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null)
log="$tmp/opencode-probe.log"; rm -f "$log"
cat > "$stubbin/opencode" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$OPENCODE_LOG"
printf '{"type":"tool_use","part":{"state":{"output":"SDLC_PROBE_OK"}}}\n'
exit 0
STUB
chmod +x "$stubbin/opencode"
out="$(cd "$repo" && PATH="$stubbin:$PATH" OPENCODE="$stubbin/opencode" OPENCODE_LOG="$log" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor --probe-models 2>&1)"; code=$?
assert_eq "doctor --probe-models passes when stub opencode returns tool_use" "$code" 0
assert_contains "doctor --probe-models logs probed models" "$out" "(tool-call ok)"
assert_contains "doctor --probe-models covers stageWorker model" "$(cat "$log")" "openrouter/test/worker"
assert_contains "doctor --probe-models covers arbiter model" "$(cat "$log")" "openrouter/test/arbiter"
cat > "$stubbin/opencode" <<'STUB'
#!/bin/sh
printf '{"error":{"message":"Function tools with reasoning_effort are not supported"}}
'
exit 1
STUB
chmod +x "$stubbin/opencode"
out="$(cd "$repo" && PATH="$stubbin:$PATH" OPENCODE="$stubbin/opencode" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor --probe-models 2>&1 || true)"
assert_contains "doctor --probe-models fails closed on provider tool error" "$out" "model probe failed"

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

# verify-reviews + review-triage.md (Variant A: arbiter owns pass/fix; reviewers do not veto rejected noise)
printf '**Reviewer:** glm  **Status:** fail\n**Round:** 1\n**Head:** %s\n| 1 | standards | blocking | regression | src/a.ts:1 | nit | - | rename |\n' "$head" > "$repo/.agent/1/reports/review-glm.md"
cat > "$repo/.agent/1/reports/review-triage.md" <<EOF
**Arbiter:** review-arbiter  **Verdict:** pass
**Round:** 1
**Head:** $head

## Action list (FIX)
| # | Sources | Axis | File:line | Verified Repro | Minimal Fix |
|---|---------|------|-----------|----------------|-------------|

## Rejected (noise / false positive / out of scope)
| # | Sources | Axis | File:line | Reason & evidence |
|---|---------|------|-----------|-------------------|
| 1 | glm:1 | standards | src/a.ts:1 | Style preference without repro |
EOF
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1)"; code=$?
assert_eq "verify-reviews accepts reviewer fail when review-triage.md certifies pass" "$code" 0
assert_contains "verify-reviews logs arbiter override for failed reviewer" "$out" "overridden by review-triage.md pass"
cat > "$repo/.agent/1/reports/review-triage.md" <<EOF
**Arbiter:** review-arbiter  **Verdict:** pass
**Round:** 1
**Head:** $head

## Action list (FIX)
| # | Sources | Axis | File:line | Verified Repro | Minimal Fix |
|---|---------|------|-----------|----------------|-------------|
| 1 | glm:1 | spec | src/a.ts:1 | pytest | fix bug |
EOF
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews rejects triage pass with non-empty FIX table" "$out" "says pass but still lists 1 item"
sed -i 's/\*\*Verdict:\*\* pass/**Verdict:** fix/' "$repo/.agent/1/reports/review-triage.md"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews rejects triage fix verdict" "$out" "review-triage.md says fix"
cat > "$repo/.agent/1/reports/review-triage.md" <<EOF
**Arbiter:** review-arbiter  **Verdict:** pass
**Round:** 2
**Head:** $head

## Action list (FIX)
| # | Sources | Axis | File:line | Verified Repro | Minimal Fix |
|---|---------|------|-----------|----------------|-------------|
EOF
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews rejects triage report from wrong round" "$out" "review-triage.md is not round 1"
sed -i 's/\*\*Round:\*\* 2/**Round:** 1/' "$repo/.agent/1/reports/review-triage.md"
rm -f "$repo/.agent/1/reports/review-qwen.md"
(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" >/dev/null 2>&1); code=$?
assert_eq "verify-reviews passes when minReviewers reports are present" "$code" 0
rm -f "$repo/.agent/1/reports/review-haiku.md"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" 2>&1 || true)"
assert_contains "verify-reviews fails when fewer than minReviewers reports exist" "$out" "required reviewer family report(s) valid"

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

# ---------- review-round & complexity budget ----------
repo="$(new_repo rr)"
mkdir -p "$repo/.agent/12/reports"
printf 'plan\n' > "$repo/.agent/12/plan.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 12 plan pass --artifact .agent/12/plan.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh plan pass requires --complexity" "$code" 1
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 12 plan pass --artifact .agent/12/plan.md --complexity complex >/dev/null 2>&1); code=$?
assert_eq "gate.sh plan pass records complexity" "$code" 0
assert_eq "run.json records complexity" "$(jq -r '.complexity' "$repo/.agent/12/run.json")" "complex"
assert_eq "run.json records roundBudget 3 for complex" "$(jq -r '.roundBudget' "$repo/.agent/12/run.json")" "3"
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 12 plan pass --artifact .agent/12/plan.md --complexity simple 2>&1 || true)"
assert_contains "gate.sh refuses mutating complexity once stamped" "$out" "complexity is immutable"
# The stamped roundBudget stays authoritative if the manifest config changes
# or plan is re-stamped at the same complexity.
(cd "$repo" && jq '.gates.complexityRounds.complex = 9' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && git add -A && git commit -qm config)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 12 plan pass --artifact .agent/12/plan.md --complexity complex >/dev/null 2>&1); code=$?
assert_eq "gate.sh allows re-stamping plan at the same complexity" "$code" 0
assert_eq "re-stamping plan keeps the stamped roundBudget" "$(jq -r '.roundBudget' "$repo/.agent/12/run.json")" "3"

h1="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h1" >/dev/null 2>&1); code=$?
assert_eq "review-round opens round 1" "$code" 0
assert_eq "review-round records the issue as a string" "$(jq -r '.issue | type' "$repo/.agent/12/reviews.json")" "string"
assert_eq "review-round round 1 is open" "$(jq -r '.rounds[0].status' "$repo/.agent/12/reviews.json")" "open"
assert_eq "review-round round 1 is full" "$(jq -r '.rounds[0].kind' "$repo/.agent/12/reviews.json")" "full"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h1" >/dev/null 2>&1); code=$?
assert_eq "review-round refuses a duplicate dispatch at the same head" "$code" 1
assert_contains "review-round status lists the round and budget" "$(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh status 12)" "round 1/3"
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
assert_eq "review-round round 2 is automatic fix-verify" "$(jq -r '.rounds[1].kind' "$repo/.agent/12/reviews.json")" "fix-verify"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh close 12 "$h3" fail --blocking glm:B1=src/b.ts >/dev/null 2>&1); code=$?
assert_eq "review-round closes round 2 fail with a blocking finding" "$code" 0
(cd "$repo" && printf 'export const c = 3\n' > src/c.ts && git add -A && git commit -qm fix)
h4="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h4" >/dev/null 2>&1); code=$?
assert_eq "review-round opens round 3 automatically as fix-verify" "$code" 0
assert_eq "review-round round 3 is fix-verify" "$(jq -r '.rounds[2].kind' "$repo/.agent/12/reviews.json")" "fix-verify"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh close 12 "$h4" fail >/dev/null 2>&1)
(cd "$repo" && printf 'export const d = 4\n' > src/d.ts && git add -A && git commit -qm fix2)
h5="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 12 "$h5" 2>&1 || true)"
assert_contains "review-round refuses round 4 when complex budget (3) is exhausted" "$out" "round budget (3) exhausted"

# simple complexity (1 round): audit wave cap + final-round fix verified by check+test
repo="$(new_repo rr-simple)"
mkdir -p "$repo/.agent/15/reports"
printf 'plan\n' > "$repo/.agent/15/plan.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 plan pass --artifact .agent/15/plan.md --complexity simple >/dev/null 2>&1)
hs1="$(git -C "$repo" rev-parse HEAD)"
printf 'ok\n' > "$repo/.agent/15/reports/security.md"
printf 'fail\n' > "$repo/.agent/15/reports/ux.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 security pass --artifact .agent/15/reports/security.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh allows audit wave 1 (security)" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 ux fail --artifact .agent/15/reports/ux.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh allows second audit on same wave 1 HEAD (ux)" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 15 "$hs1" >/dev/null 2>&1)
for fam in glm haiku qwen; do
  printf '**Reviewer:** %s  **Status:** fail\n**Round:** 1\n**Head:** %s\n\n| # | Axis | Severity | Origin | File:line | Why | Repro | Fix |\n|---|------|----------|--------|-----------|-----|-------|-----|\n| B1 | spec | blocking | regression | src/a.ts:1 | bug | `cmd` | fix |\n' "$fam" "$hs1" > "$repo/.agent/15/reports/review-$fam.md"
done
printf '**Round:** 1\n**Head:** %s\n**Verdict:** fix\n\n## Action list (FIX)\n| # | Item |\n|---|------|\n| 1 | fix bug |\n' "$hs1" > "$repo/.agent/15/reports/review-triage.md"
printf 'Round 1 at %s\n' "${hs1:0:7}" > "$repo/.agent/15/reports/review.md"
(cd "$repo" && printf 'export const fixed = 1\n' > src/a.ts && git add -A && git commit -qm final-fix)
hs2="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 ux pass --artifact .agent/15/reports/ux.md 2>&1 || true)"
assert_contains "gate.sh blocks audit wave 2 when simple budget (1) is exhausted" "$out" "audit round budget (1) exhausted"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 15 "$hs2" 2>&1 || true)"
assert_contains "verify-reviews requires passing check+test for final-round fix" "$out" "require passing check gate"
printf 'ok\n' > "$repo/.agent/15/reports/check.md"
printf 'ok\n' > "$repo/.agent/15/reports/test.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 check pass --artifact .agent/15/reports/check.md >/dev/null 2>&1)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 test pass --artifact .agent/15/reports/test.md >/dev/null 2>&1)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 15 review pass --artifact .agent/15/reports/review.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh review pass accepts final-round fix once check+test pass" "$code" 0
assert_eq "reviews.json records fixedHead on final-round fix" "$(jq -r '.rounds[0].fixedHead' "$repo/.agent/15/reviews.json")" "$hs2"
# A test-only delta after fixedHead carries forward; a source delta does not.
(cd "$repo" && mkdir -p tests && printf 'export const t = 1\n' > tests/t.test.ts && git add -A && git commit -qm test-only)
hs_test="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 15 "$hs_test" >/dev/null 2>&1); code=$?
assert_eq "verify-reviews carries a test-only delta after final fixedHead" "$code" 0
(cd "$repo" && printf 'export const more = 2\n' > src/more.ts && git add -A && git commit -qm post-fix)
hs3="$(git -C "$repo" rev-parse HEAD)"
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 15 "$hs3" 2>&1 || true)"
assert_contains "verify-reviews rejects source delta after final fixedHead" "$out" "source changed after the reviewed head"

# A clean pass at the final budget cannot absorb a later source delta.
repo="$(new_repo rr-pass-delta)"
mkdir -p "$repo/.agent/16/reports"
printf 'plan\n' > "$repo/.agent/16/plan.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 16 plan pass --artifact .agent/16/plan.md --complexity simple >/dev/null 2>&1)
hp1="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-round.sh start 16 "$hp1" >/dev/null 2>&1)
for fam in glm haiku qwen; do
  printf '**Reviewer:** %s  **Status:** pass\n**Round:** 1\n**Head:** %s\n' "$fam" "$hp1" > "$repo/.agent/16/reports/review-$fam.md"
done
printf 'Round 1 at %s\n' "${hp1:0:7}" > "$repo/.agent/16/reports/review.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 16 review pass --artifact .agent/16/reports/review.md >/dev/null 2>&1)
(cd "$repo" && printf 'export const b = 2\n' > src/a.ts && git add -A && git commit -qm change)
hp2="$(git -C "$repo" rev-parse HEAD)"
printf 'ok\n' > "$repo/.agent/16/reports/check.md"
printf 'ok\n' > "$repo/.agent/16/reports/test.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 16 check pass --artifact .agent/16/reports/check.md >/dev/null 2>&1)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 16 test pass --artifact .agent/16/reports/test.md >/dev/null 2>&1)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 16 "$hp2" 2>&1 || true)"
assert_contains "verify-reviews rejects source delta after a clean final-round pass" "$out" "source changed after the reviewed head"
out="$(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 16 review pass --artifact .agent/16/reports/review.md 2>&1 || true)"
assert_contains "gate.sh refuses review pass for source delta after clean final pass" "$out" "source changed after the reviewed head"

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


# ---------- stack packs and portability ----------
new_stack_repo() {
  local name="$1" fixture="$2" jqfilter="${3:-}"
  local dir="$tmp/$name"
  rm -rf "$dir"
  mkdir -p "$dir/.agents" "$dir/.opencode"
  cp -a "$pipeline/conformance/fixtures/stacks/$fixture/." "$dir/"
  git -C "$dir" init -q -b main
  git -C "$dir" config user.email test@example.test
  git -C "$dir" config user.name Test
  ln -s "$pipeline" "$dir/.agents/pipeline"
  cp "$pipeline/templates/sdlc.example.json" "$dir/.agents/sdlc.json"
  if [ -n "$jqfilter" ]; then
    jq "$jqfilter" "$dir/.agents/sdlc.json" > "$dir/.agents/sdlc.json.tmp" && mv "$dir/.agents/sdlc.json.tmp" "$dir/.agents/sdlc.json"
  fi
  printf 'node_modules\n.agent\n__pycache__\n' > "$dir/.gitignore"
  git -C "$dir" add -A
  git -C "$dir" commit -qm base
  printf '%s' "$dir"
}

repo="$(new_stack_repo django-delta django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '\n    def test_more(self):\n        self.assertEqual(1, 1)\n' >> app/tests/test_views.py && git add -A && git commit -qm test)
assert_eq "delta test-only for Django test layout" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "test-only"
(cd "$repo" && printf 'more\n' >> docs/adr/0001-initial.md && git add -A && git commit -qm docs)
assert_eq "delta docs-only for configured markdown" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "docs-only"

repo="$(new_stack_repo django-mig django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf 'from django.db import migrations\n\nclass Migration:\n    operations = [migrations.RemoveField(model_name="Visit", name="title")]\n' > app/migrations/0002_remove.py && git add -A && git commit -qm mig)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "Django pack flags RemoveField migration" "$code" 1
assert_contains "Django destructive migration location" "$out" "destructive-migration app/migrations/0002_remove.py:4"

repo="$(new_stack_repo django-ui django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '<div style="color:#ff0000;padding:13px">x</div>\n' >> app/templates/visit.html && printf 'root.style.color = "#00ff00";\n' >> app/static/js/chat.js && git add -A && git commit -qm ui)
out="$(cd "$repo" && bash .agents/pipeline/scripts/ui-values.sh HEAD~1 2>&1)"; code=$?
assert_eq "ui-values scans Django templates and static JS" "$code" 1
assert_contains "ui-values flags Django template" "$out" "app/templates/visit.html"
assert_contains "ui-values flags static JS" "$out" "app/static/js/chat.js"

repo="$(new_stack_repo django-noqa django '.stack.packs = ["python","django","vanilla-js","postgres"] | .quality.allowedSuppressions = [{"id":"python.noqa","allow":["PLC0415"],"requireComment":true}]')"
(cd "$repo" && printf '# noqa: PLC0415  # deliberate circular import\n' >> app/tests/test_views.py && git add -A && git commit -qm allowed)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan allows justified configured noqa code" "$code" 0
(cd "$repo" && printf '# noqa: PLC0415\n' >> app/tests/test_views.py && git add -A && git commit -qm missing-comment)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan requires a comment for allowed noqa" "$code" 1
repo="$(new_stack_repo django-noqa-deny django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '# noqa: PLC0415\n' >> app/tests/test_views.py && git add -A && git commit -qm denied)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "quality-scan still flags unconfigured noqa" "$code" 1

repo="$(new_stack_repo django-deps django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '[project]\nname = "fixture-django"\nversion = "0.1.0"\nrequires-python = ">=3.12"\ndependencies = ["django~=6.0", "requests~=2.33.0", "pytest~=8.0"]\n' > pyproject.toml && git add -A && git commit -qm deps)
out="$(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 2>&1)"; code=$?
assert_eq "python extractor flags bulk dependency addition" "$code" 1
assert_contains "python dep-guard names pyproject" "$out" "bulk dependency addition in pyproject.toml"
repo="$(new_stack_repo django-lock django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '# lock refresh\n' >> uv.lock && git add -A && git commit -qm lock)
out="$(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 2>&1)"; code=$?
assert_eq "python extractor flags lockfile without manifest" "$code" 1
assert_contains "python lockfile rule" "$out" "lockfile changed without a manifest change"
repo="$(new_stack_repo django-one-dep django '.stack.packs = ["python","django","vanilla-js","postgres"]')"
(cd "$repo" && printf '[project]\nname = "fixture-django"\nversion = "0.1.0"\nrequires-python = ">=3.12"\ndependencies = ["django~=6.0", "requests~=2.33.0"]\n' > pyproject.toml && git add -A && git commit -qm dep)
(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 >/dev/null 2>&1); code=$?
assert_eq "python extractor allows one dependency change" "$code" 0

repo="$(new_stack_repo spa-ts spa-ts)"
(cd "$repo" && printf 'export const Btn = () => <div style={{color:"#ff0000"}} />\n' >> src/Button.tsx && git add -A && git commit -qm ui)
out="$(cd "$repo" && bash .agents/pipeline/scripts/ui-values.sh HEAD~1 2>&1)"; code=$?
assert_eq "ui-values still scans TSX SPA fixture" "$code" 1
(cd "$repo" && printf '\nit("more", () => { expect(1).toBe(1); });\n' >> tests/button.test.ts && git add -A && git commit -qm test)
assert_eq "delta test-only for TS SPA test layout" "$(cd "$repo" && delta_kind HEAD~1 HEAD)" "test-only"

repo="$(new_stack_repo go-deps go '.stack.packs = ["go"]')"
(cd "$repo" && printf 'module example.test/fixture\n\ngo 1.22\n\nrequire (\n\texample.com/a v1.0.0\n\texample.com/b v1.0.0\n\texample.com/c v1.0.0\n\texample.com/d v1.0.0\n)\n' > go.mod && git add -A && git commit -qm deps)
out="$(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 2>&1)"; code=$?
assert_eq "go extractor flags bulk dependency addition" "$code" 1
assert_contains "go dep-guard names go.mod" "$out" "bulk dependency addition in go.mod"

repo="$(new_stack_repo rust-deps rust '.stack.packs = ["rust"]')"
(cd "$repo" && printf '[package]\nname = "fixture"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\nserde = "1.0"\nregex = "1.0"\nclap = "4.0"\n' > Cargo.toml && git add -A && git commit -qm deps)
out="$(cd "$repo" && bash .agents/pipeline/scripts/dep-guard.sh HEAD~1 2>&1)"; code=$?
assert_eq "rust extractor flags bulk dependency addition" "$code" 1
assert_contains "rust dep-guard names Cargo.toml" "$out" "bulk dependency addition in Cargo.toml"

# consumer check plugin + sdlc check run
repo="$(new_repo check-plugin)"
mkdir -p "$repo/.agents/checks"
cat > "$repo/.agents/checks/no-todo" <<'STUB'
#!/usr/bin/env bash
if grep -q TODO src/a.ts 2>/dev/null; then
  printf '%s\n' '{"findings":[{"rule":"no-todo","file":"src/a.ts","line":1,"severity":"error"}]}'
  exit 1
fi
printf '%s\n' '{"findings":[]}'
STUB
chmod +x "$repo/.agents/checks/no-todo"
(cd "$repo" && printf '// TODO fix\nexport const a = 1\n' > src/a.ts && git add -A && git commit -qm todo)
out="$(cd "$repo" && .agents/pipeline/bin/sdlc check run --stage full --only no-todo --base HEAD~1 --head HEAD 2>&1)"; code=$?
assert_eq "check run runs a consumer check plugin" "$code" 1
assert_contains "check run aggregates plugin findings" "$out" '"rule":"no-todo"'

# governance flag-for-human
repo="$(new_repo governance)"
(cd "$repo" && printf 'Rules.\n' > AGENTS.md && git add -A && git commit -qm rules)
(cd "$repo" && jq '.governance.ruleEdits = "flag-for-human"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && git add -A && git commit -qm gov)
(cd "$repo" && printf 'More rules.\n' >> AGENTS.md && git add -A && git commit -qm edit)
out="$(cd "$repo" && bash .agents/pipeline/scripts/quality-scan.sh HEAD~1 2>&1)"; code=$?
assert_eq "flag-for-human does not fail the floor on rule edits" "$code" 0
assert_contains "flag-for-human names the rule edit for review" "$out" "rule-edit-for-review AGENTS.md:1"

# reviewer list, extra skills, verify-reviews
repo="$(new_repo reviewers-custom)"
(cd "$repo" && jq '.models.reviewers = [{"name":"alpha","model":"review-a/model-a"},{"name":"beta","model":"review-b/model-b"}] | .models.minReviewers = 2 | .agents.extraSkills = ["repo-skill"]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
rm -rf "$repo/.opencode/agents"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null)
assert_eq "render-agents renders arbitrary reviewer names" "$(ls "$repo/.opencode/agents"/reviewer-*.md 2>/dev/null | wc -l | tr -d ' ')" "2"
assert_contains "render-agents includes extra skills in implementer" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "repo-skill"'
assert_contains "render-agents includes custom reviewer subagents" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "reviewer-alpha"'
assert_contains "render-agents includes second custom reviewer subagent" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "reviewer-beta"'
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"; printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor >/dev/null 2>&1); code=$?
assert_eq "doctor accepts custom reviewer list and extra skills" "$code" 0
head="$(git -C "$repo" rev-parse HEAD)"; short="${head:0:7}"
mkdir -p "$repo/.agent/1/reports"
jq -n --arg h "$head" '{issue:1,rounds:[{round:1,kind:"initial",base:$h,head:$h,status:"pass",reports:{alpha:"reports/review-alpha.md",beta:"reports/review-beta.md"}}]}' > "$repo/.agent/1/reviews.json"
for f in alpha beta; do printf '**Reviewer:** %s **Status:** pass\n**Round:** 1\n**Head:** %s\n' "$f" "$head" > "$repo/.agent/1/reports/review-$f.md"; done
printf 'Round | Head\n1 | %s\n' "$short" > "$repo/.agent/1/reports/review.md"
(cd "$repo" && bash .agents/pipeline/scripts/verify-reviews.sh 1 "$head" >/dev/null 2>&1); code=$?
assert_eq "verify-reviews accepts the configured two families" "$code" 0

# reviewer model families: vendor, not provider
repo="$(new_repo reviewer-families)"
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"; printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
(cd "$repo" && jq '.models.implementer = "github-copilot/gemini-4-neon" | .models.reviewers = [{"name":"luna","model":"github-copilot/gpt-6-luna#high"},{"name":"haiku","model":"github-copilot/claude-haiku-5.5#high"},{"name":"custom","model":"self-hosted/custom-coder#high","family":"zhipu"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
rm -rf "$repo/.opencode/agents"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null)
(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor >/dev/null 2>&1); code=$?
assert_eq "doctor accepts reviewers on one provider with distinct families" "$code" 0
(cd "$repo" && jq '.models.reviewers = [{"name":"luna","model":"github-copilot/gpt-6-luna#high"},{"name":"terra","model":"azure/gpt-6.1-terra#high"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects two reviewers from the same model family across providers" "$out" "share model family 'openai'"
(cd "$repo" && jq '.models.reviewers = [{"name":"haiku","model":"claude-agent/haiku"},{"name":"sonnet","model":"github-copilot/claude-sonnet-5.5#high"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor detects anthropic family for claude-agent/haiku" "$out" "share model family 'anthropic'"
(cd "$repo" && jq '.models.reviewers = [{"name":"coder-a","model":"self-hosted/custom-coder#low"},{"name":"coder-b","model":"self-hosted/custom-coder#high"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor strips variant suffix when deriving fallback family" "$out" "share model family 'custom-coder'"
(cd "$repo" && jq '.models.reviewers = [{"name":"gem","model":"azure/gemini-4-neon#high"},{"name":"haiku","model":"github-copilot/claude-haiku-5.5#high"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects reviewer in the implementer's model family" "$out" "implementer's model family (google)"
jq empty "$pipeline/contracts/schemas/sdlc.schema.json" >/dev/null 2>&1; code=$?
assert_eq "sdlc.schema.json is valid JSON" "$code" 0

# preview health and wait-for-preview checkMap/head
repo="$(new_repo health)"
mkdir -p "$repo/.agents/adapters"
cat > "$repo/.agents/adapters/environment" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  capabilities) printf '%s\n' '{"capabilities":["provision","url","seed","wait-healthy","logs","teardown"]}' ;;
  url) printf '%s\n' '{"base":"https://preview.example.test","hosts":{"clinic1":"https://c1.preview.example.test"},"actors":[]}' ;;
  wait-healthy) printf '{"env":"preview","head":"%s","seedMarker":"seed-1","providerModes":{"ai":"mock"}}\n' "${STUB_HEAD:-}" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$repo/.agents/adapters/environment"
head="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && STUB_HEAD="$head" bash .agents/pipeline/scripts/check-preview-health.sh 7 --expected-head "$head" >/dev/null 2>&1); code=$?
assert_eq "preview health accepts valid identity payload" "$code" 0
(cd "$repo" && STUB_HEAD="0000000000000000000000000000000000000000" bash .agents/pipeline/scripts/check-preview-health.sh 7 --expected-head "$head" >/dev/null 2>&1); code=$?
assert_eq "preview health rejects stale head" "$code" 1
(cd "$repo" && STUB_HEAD="$head" bash .agents/pipeline/scripts/check-preview-health.sh --url https://preview.example.test --expected-head "$head" >/dev/null 2>&1); code=$?
assert_eq "preview health accepts explicit --url without a PR" "$code" 0

repo="$(new_repo preview-map)"
(cd "$repo" && jq '.environment.checks = ["preview/deploy"] | .environment.checkMap = {"preview/deploy":"Preview / deploy"}' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && git add -A && git commit -qm map)
head="$(git -C "$repo" rev-parse HEAD)"
mkdir -p "$repo/.agents/adapters"
cat > "$repo/.agents/adapters/ci" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  capabilities) printf '%s\n' '{"capabilities":["checks","trigger"],"triggerModel":"on-push"}' ;;
  checks) printf '{"checks":[{"name":"Preview / deploy","state":"success","head":"%s"}]}\n' "${STUB_HEAD:-}" ;;
  *) exit 2 ;;
esac
STUB
cat > "$repo/.agents/adapters/environment" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  capabilities) printf '%s\n' '{"capabilities":["provision","url","seed","wait-healthy","logs","teardown"]}' ;;
  url) printf '%s\n' '{"base":"https://preview.example.test"}' ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$repo/.agents/adapters/ci" "$repo/.agents/adapters/environment"
out="$(cd "$repo" && STUB_HEAD="$head" PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview maps logical check names" "$code" 0
assert_contains "wait-for-preview prints base URL" "$out" "https://preview.example.test"
out="$(cd "$repo" && STUB_HEAD="deadbeefdeadbeefdeadbeefdeadbeefdeadbeef" PREVIEW_INTERVAL_SECONDS=0 timeout 20 bash .agents/pipeline/scripts/wait-for-preview.sh 7 5 2>&1)"; code=$?
assert_eq "wait-for-preview rejects a stale-head green check" "$code" 1
assert_contains "wait-for-preview reports stale check" "$out" "STALE"

# profiles and tier none
repo="$(new_repo profile-library)"
(cd "$repo" && jq '.profile = "library"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "profile=library; no preview environment" >/dev/null 2>&1); code=$?
assert_eq "library profile allows a reasoned preview skip" "$code" 0
(cd "$repo" && mkdir -p .agent/1/reports && printf 'u\n' > .agent/1/reports/ux.md && bash .agents/pipeline/scripts/gate.sh 1 ux pass --artifact .agent/1/reports/ux.md >/dev/null 2>&1); code=$?
assert_eq "library profile disables UX gate by default" "$code" 1

# init + config resolve/explain
repo="$tmp/init-repo"; rm -rf "$repo"; mkdir -p "$repo/.agents"; git -C "$repo" init -q
ln -s "$pipeline" "$repo/.agents/pipeline"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc init --packs python,django --profile web-app >/dev/null 2>&1); code=$?
assert_eq "sdlc init writes a manifest" "$code" 0
assert_eq "sdlc init selects the requested packs" "$(jq -c '.stack.packs' "$repo/.agents/sdlc.json")" '["python","django"]'
assert_contains "sdlc init scaffolds suggested commands" "$(jq -r '.commands.static[].id' "$repo/.agents/sdlc.json")" "django-check"
assert_eq "config resolve merges pack path patterns" "$(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc config resolve | jq -r '.paths.tests | map(select(. == "**/test_*.py")) | length')" "1"
assert_contains "config explain names pack sources" "$(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc config explain .paths.tests | jq -c .sources)" "pack:python"

# evidence command id/category and configured-command enforcement
repo="$(new_repo evidence)"
(cd "$repo" && jq '.commands.unit = "bash -c '\''exit 0'\''"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
mkdir -p "$repo/.agent/1/evidence"
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-run --category unit --command-id unit -- bash -c 'exit 0' >/dev/null 2>&1); code=$?
assert_eq "evidence records category and command id when command matches config" "$code" 0
assert_eq "evidence manifest keeps command category" "$(jq -r 'select(.category=="unit" and .commandId=="unit") | .category' "$repo/.agent/1/evidence/manifest.jsonl")" "unit"
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 auto-id --category unit -- bash -c 'exit 0' >/dev/null 2>&1); code=$?
assert_eq "evidence auto-resolves command id from a matching configured command" "$code" 0
assert_eq "evidence auto-resolved manifest records command id" "$(jq -r 'select(.slug=="auto-id") | .commandId // ""' "$repo/.agent/1/evidence/manifest.jsonl")" "unit"
out="$(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-spoof --category unit --command-id unit -- true 2>&1)"; code=$?
assert_eq "evidence rejects substituted command for configured command-id" "$code" 2
assert_contains "evidence mismatch names configured command" "$out" "requires configured command"
out="$(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-unknown --category unit --command-id nope -- true 2>&1)"; code=$?
assert_eq "evidence rejects an unconfigured command-id" "$code" 2
assert_contains "evidence unconfigured id error names the id" "$out" "not a configured command"
(cd "$repo" && jq '.commands.formatCheck = "true"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 format-check --category formatCheck --command-id formatCheck -- true >/dev/null 2>&1); code=$?
assert_eq "evidence accepts configured optional command id (formatCheck)" "$code" 0
(cd "$repo" && jq '.commands.unit = {"id":"unit-suite","run":"printf %s {targets}","targets":"{targets}"}' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-target-key --command-id unit -- printf %s src/a.ts >/dev/null 2>&1); code=$?
assert_eq "evidence matches configured targets command by command key" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-target-id --command-id unit-suite -- printf %s src/a.ts >/dev/null 2>&1); code=$?
assert_eq "evidence matches configured targets command by object id" "$code" 0
out="$(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 unit-target-bad --command-id unit -- printf %s 2>&1)"; code=$?
assert_eq "evidence rejects a targets command missing its target" "$code" 2
assert_contains "evidence targets mismatch names configured command" "$out" "requires configured command"

# gate.sh stamps head on skip too
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 ux skip --reason "no ui" >/dev/null 2>&1); code=$?
assert_eq "gate skip records head" "$(jq -r '.ux.head // ""' "$repo/.agent/1/reports/gates.json")" "$(git -C "$repo" rev-parse HEAD)"

# verify-handoff rejects stale skip stamps on final gates, but not disabled gates
repo="$(new_repo handoff-stale-skip)"
mkdir -p "$repo/.agent/1"
(cd "$repo" && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json && bash .agents/pipeline/scripts/gate.sh 1 preview skip --reason "docs-only change; preview checks skipped" >/dev/null 2>&1)
(cd "$repo" && printf 'export const b = 2\n' > src/b.ts && git add -A && git commit -qm code)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff rejects stale skip stamp" "$out" "gate stamped for another head"
assert_contains "verify-handoff names stale skipped gate" "$out" "preview:"

repo="$(new_repo handoff-disabled-skip)"
mkdir -p "$repo/.agent/1"
(cd "$repo" && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json && bash .agents/pipeline/scripts/gate.sh 1 ux skip --reason "no ui" >/dev/null 2>&1)
(cd "$repo" && printf 'export const b = 2\n' > src/b.ts && git add -A && git commit -qm code && jq '.gates.ux = false' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_not_contains "verify-handoff excludes disabled gate from stale skip check" "$out" "gate stamped for another head"

# portability lint
out="$(bash "$pipeline/scripts/check-portability.sh" "$pipeline" 2>&1)"; code=$?
assert_eq "portability lint passes on pipeline core" "$code" 0
ptmp="$tmp/portbad"; mkdir -p "$ptmp/scripts"; printf 'echo foo.py\n' > "$ptmp/scripts/bad.sh"
out="$(bash "$pipeline/scripts/check-portability.sh" "$ptmp" 2>&1)"; code=$?
assert_eq "portability lint flags hardcoded extension" "$code" 1
assert_contains "portability lint names file and line" "$out" "scripts/bad.sh:1"

# pre-push hook runs the local aggregate check and is executable
assert_eq "pre-push hook is executable" "$([ -x "$pipeline/.githooks/pre-push" ] && echo yes)" "yes"
assert_contains "pre-push hook runs bin/check.sh" "$(cat "$pipeline/.githooks/pre-push")" 'bin/check.sh'

# stage addenda are owned once by the implementer agent prompt
grep -q 'docs/agents/stages/<stage>.md' "$pipeline/agents/implementer.md" \
  || missing_addenda=yes
assert_eq "implementer prompt references the optional stage addenda" "${missing_addenda:-}" ""

# governance flag-for-human handoff labeling
repo="$(new_repo gov-label)"
git -C "$repo" branch -M main >/dev/null 2>&1 || true
(cd "$repo" && printf 'Rules.\n' > AGENTS.md && git add -A && git commit -qm rules)
(cd "$repo" && git switch -qc ticket/1 && jq '.governance.ruleEdits = "flag-for-human"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && git add -A && git commit -qm gov)
(cd "$repo" && printf 'More rules.\n' >> AGENTS.md && git add -A && git commit -qm edit)
mkdir -p "$repo/.agents/adapters" "$repo/.agent/1/reports"
cat > "$repo/.agents/adapters/codehost" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = "pr" ] && [ "${2:-}" = "label" ]; then
  printf '%s\n' "$*" >> .agent/1/label.log
  exit 0
fi
exit 2
STUB
chmod +x "$repo/.agents/adapters/codehost"
(cd "$repo" && printf '{"status":"running","pr":7,"startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json && printf '{}\n' > .agent/1/reports/gates.json && bash .agents/pipeline/scripts/verify-handoff.sh 1 >/dev/null 2>&1 || true)
assert_contains "flag-for-human handoff labels the PR" "$(cat "$repo/.agent/1/label.log" 2>/dev/null || true)" "needs-human-rules-review"

# pool preview environment requires lease/release capabilities in doctor
repo="$(new_repo pool)"
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
(cd "$repo" && jq '.environment.preview.mode = "pool"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"; printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "pool preview mode requires lease/release adapter capabilities" "$out" "missing required capabilities: lease release"

# compose dev mode requires init capability in doctor; preview.mode=dev requires dev.mode!=none
repo="$(new_repo dev-compose)"
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
(cd "$repo" && jq '.environment.dev.mode = "none" | .environment.preview.mode = "dev"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"; printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "preview.mode=dev rejects dev.mode=none" "$out" "requires environment.dev.mode != 'none'"
(cd "$repo" && jq '.environment.dev.mode = "compose" | .environment.preview.mode = "dev"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "dev.mode=compose requires init adapter capability" "$out" "missing required capabilities: init"
(cd "$repo" && jq '.environment.dev.mode = "none" | .environment.preview.mode = "ephemeral" | .environment.preview.availableAt = "worktree"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "worktree-available preview requires init adapter capability" "$out" "missing required capabilities: init"

# baseline.sh defers when unit needsEnv=dev, dev.mode=none, and a preview exists
repo="$(new_repo baseline-defer)"
(cd "$repo" && jq '.environment.dev.mode = "none" | .environment.preview.mode = "ephemeral" | .environment.preview.availableAt = "draft-pr" | .commands.unit = {"id":"unit","run":"exit 1","needsEnv":"dev"}' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 1 >/dev/null 2>&1); code=$?
assert_eq "baseline.sh defers unit needing dev when only draft-pr preview exists" "$code" 0
assert_eq "deferred baseline records deferred=true" "$(jq -r '.deferred' "$repo/.agent/1/baseline.json")" "true"
(cd "$repo" && jq '.environment.preview.availableAt = "worktree"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 2 >/dev/null 2>&1); code=$?
assert_eq "baseline.sh defers unit needing env when preview is worktree-available" "$code" 0
assert_eq "worktree-available deferred baseline records deferred=true" "$(jq -r '.deferred' "$repo/.agent/2/baseline.json")" "true"

repo="$(new_repo baseline-base)"
(cd "$repo" && git update-ref refs/remotes/origin/main HEAD && printf 'export const b = 2\n' > src/b.ts && git add -A && git commit -qm local && jq '.commands.unit = "true"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 2>&1 || true)"
assert_contains "baseline.sh refuses a HEAD that is not the base commit" "$out" "is not the base origin/main"

# every pack references an existing fixture repository
missing_fixtures=""
for pack in "$pipeline"/packs/*/pack.json; do
  name="$(basename "$(dirname "$pack")")"
  fixture="$(jq -r '.fixture // empty' "$pack")"
  if [ -z "$fixture" ] || [ ! -d "$pipeline/$fixture" ]; then
    missing_fixtures+="$name "
  fi
done
assert_eq "every stack pack points at an existing fixture repo" "$missing_fixtures" ""

# review-package.sh: initial rounds are full, fix-verify/extend rounds use prior-head delta
repo="$(new_repo review-pkg-delta)"
(cd "$repo" && git checkout -q -b feat/r1 && mkdir -p src && printf 'a1\n' > src/a.txt && printf 'b1\n' > src/b.txt && git add src && git commit -q -m "r1 changes")
r1_head="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && bash .agents/pipeline/scripts/review-package.sh 1 "$r1_head" >/dev/null 2>&1)
assert_contains "review-package round 1 uses full mode" "$(cat "$repo/.agent/1/review-package.md")" "**Mode:** full"
assert_contains "review-package round 1 diff includes a.txt" "$(cat "$repo/.agent/1/review.diff")" "src/a.txt"
# Round 1 closes fail, then an ordinary Round 2 starts at a fix head: still full
(cd "$repo" && mkdir -p .agent/1/reports && jq -n --arg h "$r1_head" '{issue:"1",rounds:[{round:1,kind:"initial",head:$h,status:"fail",blocking:[{id:"terra:1",files:["src/b.txt"]}]}]}' > .agent/1/reviews.json)
(cd "$repo" && printf 'b2\n' > src/b.txt && git add src/b.txt && git commit -q -m "r2 fix")
r2_head="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && jq --arg h "$r2_head" '.rounds += [{round:2,kind:"initial",head:$h,status:"open"}]' .agent/1/reviews.json > .agent/1/reviews.tmp && mv .agent/1/reviews.tmp .agent/1/reviews.json && bash .agents/pipeline/scripts/review-package.sh 1 "$r2_head" >/dev/null 2>&1)
assert_contains "review-package ordinary round 2 stays full" "$(cat "$repo/.agent/1/review-package.md")" "**Mode:** full"
assert_contains "review-package ordinary round 2 full diff includes a.txt" "$(cat "$repo/.agent/1/review.diff")" "src/a.txt"
# Round 2 closes fail, Round 3 fix-verify starts after a fix commit touching only b.txt
(cd "$repo" && jq '.rounds[-1].status = "fail" | .rounds[-1].blocking = [{id:"terra:1",files:["src/b.txt"]}]' .agent/1/reviews.json > .agent/1/reviews.tmp && mv .agent/1/reviews.tmp .agent/1/reviews.json)
(cd "$repo" && printf 'b3\n' > src/b.txt && git add src/b.txt && git commit -q -m "r3 fix")
r3_head="$(git -C "$repo" rev-parse HEAD)"
(cd "$repo" && jq --arg h "$r3_head" '.rounds += [{round:3,kind:"fix-verify",head:$h,status:"open"}]' .agent/1/reviews.json > .agent/1/reviews.tmp && mv .agent/1/reviews.tmp .agent/1/reviews.json && bash .agents/pipeline/scripts/review-package.sh 1 "$r3_head" >/dev/null 2>&1)
assert_contains "review-package fix-verify round uses fix-verify mode" "$(cat "$repo/.agent/1/review-package.md")" "**Mode:** fix-verify"
assert_contains "review-package fix-verify lists prior blocking id and file" "$(cat "$repo/.agent/1/review-package.md")" '- `terra:1` — src/b.txt'
assert_contains "review-package fix-verify delta diff includes b.txt" "$(cat "$repo/.agent/1/review.diff")" "src/b.txt"
if grep -q "src/a.txt" "$repo/.agent/1/review.diff"; then
  fail=$((fail + 1)); echo "FAIL: review-package fix-verify delta diff should exclude untouched a.txt"
else
  pass=$((pass + 1)); echo "ok: review-package fix-verify delta diff excludes untouched a.txt"
fi
# --full override still produces full package
(cd "$repo" && bash .agents/pipeline/scripts/review-package.sh 1 "$r3_head" --full >/dev/null 2>&1)
assert_contains "review-package --full forces full mode" "$(cat "$repo/.agent/1/review-package.md")" "**Mode:** full"

# review-package resolves baseBranch from resolved config instead of hardcoded main
repo="$(new_repo review-basebranch)"
(cd "$repo" && git branch develop HEAD && jq '.baseBranch = "develop"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && printf 'main only\n' > src/main-only.txt && git add -A && git commit -qm base-config)
(cd "$repo" && git switch -qc feat/review && printf 'feature\n' > src/feature.txt && git add -A && git commit -qm feature && bash .agents/pipeline/scripts/review-package.sh 1 HEAD >/dev/null 2>&1)
assert_contains "review-package uses configured baseBranch" "$(cat "$repo/.agent/1/review.diff")" "src/main-only.txt"
assert_contains "review-package diff includes feature change" "$(cat "$repo/.agent/1/review.diff")" "src/feature.txt"

# render-agents renders stage-worker and allows implementer to spawn it
repo="$(new_repo stage-worker-render)"
(cd "$repo" && jq '.models.stageWorker = "openrouter/test/worker"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_eq "render-agents creates stage-worker.md" "$( [ -f "$repo/.opencode/agents/stage-worker.md" ] && echo yes || echo no )" "yes"
assert_contains "stage-worker uses configured stageWorker model" "$(cat "$repo/.opencode/agents/stage-worker.md")" "model: openrouter/test/worker"
assert_contains "implementer allows stage-worker subagent" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "stage-worker"'
assert_contains "implementer renders default security audit" "$(cat "$repo/.opencode/agents/implementer.md")" '`security` (skill `sdlc-security`, blocking)'
assert_contains "implementer renders default adversarial audit" "$(cat "$repo/.opencode/agents/implementer.md")" '`adversarial` (skill `sdlc-adversarial`, blocking)'
assert_contains "implementer renders default ux audit" "$(cat "$repo/.opencode/agents/implementer.md")" '`ux` (skill `sdlc-ux`, blocking)'
assert_contains "implementer renders default code-simplification audit" "$(cat "$repo/.opencode/agents/implementer.md")" '`code-simplification` (skill `sdlc-code-simplification`, blocking)'
assert_contains "stage-worker denies nested subagents" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'action: subagent'
assert_contains "stage-worker documents parallel audit read-only rule" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'Parallel audit mode'
assert_contains "stage-worker denies pytest shell execution" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "*pytest*"'
assert_contains "stage-worker denies bun test shell execution" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "*bun* test*"'
assert_contains "stage-worker denies go test shell execution" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "*go test*"'
assert_contains "stage-worker denies cargo test shell execution" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "*cargo test*"'
assert_contains "stage-worker denies Django manage.py test shell execution" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "*manage.py test*"'
first_reviewer="$(ls "$repo/.opencode/agents"/reviewer-*.md | head -n 1)"
assert_contains "reviewer restricts shell to read-only git" "$(cat "$first_reviewer")" 'resource: "git rev-parse*"'
assert_not_contains "reviewer does not allow unrestricted shell" "$(awk '/action: shell/{getline; r=$0; getline; print r, $0}' "$first_reviewer")" 'resource: "*"     effect: allow'

# gate.sh handles concurrent writes without losing gate entries
repo="$(new_repo gate-concurrent)"
mkdir -p "$repo/.agent/1/reports"
printf 'sec\n' > "$repo/.agent/1/reports/security.md"
printf 'adv\n' > "$repo/.agent/1/reports/adversarial.md"
printf 'ux\n' > "$repo/.agent/1/reports/ux.md"
printf 'simp\n' > "$repo/.agent/1/reports/code-simplification.md"
(
  cd "$repo" || exit
  bash .agents/pipeline/scripts/gate.sh 1 security pass --artifact .agent/1/reports/security.md >/dev/null &
  p1=$!
  bash .agents/pipeline/scripts/gate.sh 1 adversarial pass --artifact .agent/1/reports/adversarial.md >/dev/null &
  p2=$!
  bash .agents/pipeline/scripts/gate.sh 1 ux pass --artifact .agent/1/reports/ux.md >/dev/null &
  p3=$!
  bash .agents/pipeline/scripts/gate.sh 1 code-simplification pass --artifact .agent/1/reports/code-simplification.md >/dev/null &
  p4=$!
  wait "$p1" "$p2" "$p3" "$p4"
)
assert_eq "concurrent gate.sh preserves security status" "$(jq -r '.security.status // ""' "$repo/.agent/1/reports/gates.json")" "pass"
assert_eq "concurrent gate.sh preserves adversarial status" "$(jq -r '.adversarial.status // ""' "$repo/.agent/1/reports/gates.json")" "pass"
assert_eq "concurrent gate.sh preserves ux status" "$(jq -r '.ux.status // ""' "$repo/.agent/1/reports/gates.json")" "pass"
assert_eq "concurrent gate.sh preserves code-simplification status" "$(jq -r '."code-simplification".status // ""' "$repo/.agent/1/reports/gates.json")" "pass"

# modular parallel audits (.audits in manifest): override defaults, remove built-ins, add custom skill or instructions file
repo="$(new_repo custom-audits)"
mkdir -p "$repo/.agents/adapters" "$repo/docs/agents/audits"
cp -a "$pipeline/conformance/fixtures/adapters/." "$repo/.agents/adapters/"
printf '# Custom audit instructions\n' > "$repo/docs/agents/audits/custom-check.md"
(cd "$repo" && jq '.audits = [{"id":"custom-blocking","skill":"my-custom-skill","blocking":true,"description":"Custom blocking audit"},{"id":"custom-advisory","instructions":"docs/agents/audits/custom-check.md","blocking":false}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_contains "render-agents adds custom audit skill to stage-worker" "$(cat "$repo/.opencode/agents/stage-worker.md")" 'resource: "my-custom-skill"'
assert_contains "render-agents lists blocking custom audit in implementer" "$(cat "$repo/.opencode/agents/implementer.md")" '`custom-blocking` (skill `my-custom-skill`, blocking)'
assert_contains "render-agents lists instructions-based advisory audit in implementer" "$(cat "$repo/.opencode/agents/implementer.md")" '`custom-advisory` (instructions `docs/agents/audits/custom-check.md`, advisory)'
assert_not_contains "overriding .audits removes omitted built-in security audit" "$(cat "$repo/.opencode/agents/implementer.md")" '`security` (skill `sdlc-security`'
stubbin="$repo/.stubbin"; mkdir -p "$stubbin"; printf '#!/bin/sh\nexit 0\n' > "$stubbin/bun"; chmod +x "$stubbin/bun"
(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor >/dev/null 2>&1); code=$?
assert_eq "doctor accepts valid modular audits (skill + instructions)" "$code" 0

# gate.sh accepts configured audits (pass and skip) and rejects removed/unconfigured ones
mkdir -p "$repo/.agent/1/reports"
printf 'blk ok\n' > "$repo/.agent/1/reports/custom-blocking.md"
printf 'adv note\n' > "$repo/.agent/1/reports/custom-advisory.md"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 custom-blocking pass --artifact .agent/1/reports/custom-blocking.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh accepts pass for configured custom audit" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 custom-advisory skip --reason "not applicable" >/dev/null 2>&1); code=$?
assert_eq "gate.sh accepts reasoned skip for configured custom audit" "$code" 0
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 security pass --artifact .agent/1/reports/custom-advisory.md >/dev/null 2>&1); code=$?
assert_eq "gate.sh rejects built-in audit removed from .audits" "$code" 1

# verify-handoff.sh enforces configured audits (missing, blocking fail vs advisory fail; removed security not required)
out="$(cd "$repo" && printf '{"status":"running","startedAt":"2026-01-01T00:00:00Z"}\n' > .agent/1/run.json && printf '{}\n' > .agent/1/reports/gates.json && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff flags missing configured custom audit" "$out" "custom-blocking"
assert_contains "verify-handoff flags missing advisory custom audit" "$out" "custom-advisory"
assert_not_contains "verify-handoff does not require removed security audit" "$out" "security"
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 custom-blocking fail --artifact .agent/1/reports/custom-blocking.md >/dev/null 2>&1)
(cd "$repo" && bash .agents/pipeline/scripts/gate.sh 1 custom-advisory fail --artifact .agent/1/reports/custom-advisory.md >/dev/null 2>&1)
out="$(cd "$repo" && bash .agents/pipeline/scripts/verify-handoff.sh 1 2>&1 || true)"
assert_contains "verify-handoff blocks on failing blocking custom audit" "$out" "custom-blocking: fail"
assert_not_contains "verify-handoff allows fail on advisory custom audit" "$out" "custom-advisory: fail"

# doctor rejects core stage collision, duplicate ids, missing skill/instructions, and missing instructions file
(cd "$repo" && jq '.audits = [{"id":"review","skill":"my-rev"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects audit colliding with core stage" "$out" "collides with core stage"
(cd "$repo" && jq '.audits = [{"id":"dup","skill":"a"},{"id":"dup","skill":"b"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects duplicate audit ids" "$out" "duplicate audit id"
(cd "$repo" && jq '.audits = [{"id":"no-src"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor requires skill or instructions on audit" "$out" "must specify skill and/or instructions"
(cd "$repo" && jq '.audits = [{"id":"bad-path","instructions":"docs/agents/audits/missing.md"}]' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor flags missing audit instructions file" "$out" "audit instructions file not found"

# render-agents renders review-arbiter (fallback + explicit model) and doctor enforces independence
repo="$(new_repo review-arbiter-render)"
first_reviewer_model="$(jq -r 'if (.models.reviewers | type) == "array" then .models.reviewers[0].model else (.models.reviewers | to_entries[0].value) end' "$repo/.agents/sdlc.json")"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_eq "render-agents creates review-arbiter.md" "$( [ -f "$repo/.opencode/agents/review-arbiter.md" ] && echo yes || echo no )" "yes"
assert_contains "review-arbiter falls back to first reviewer model" "$(cat "$repo/.opencode/agents/review-arbiter.md")" "model: $first_reviewer_model"
assert_contains "implementer allows review-arbiter subagent" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "review-arbiter"'
assert_contains "review-arbiter denies nested subagents" "$(cat "$repo/.opencode/agents/review-arbiter.md")" 'action: subagent'
(cd "$repo" && jq '.models.batchDependencyResolver = "openrouter/test/resolver-only"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_contains "review-arbiter prefers an independent batchDependencyResolver model" "$(cat "$repo/.opencode/agents/review-arbiter.md")" "model: openrouter/test/resolver-only"
(cd "$repo" && jq '.models.arbiter = "openrouter/test/arbiter"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_contains "review-arbiter uses configured models.arbiter" "$(cat "$repo/.opencode/agents/review-arbiter.md")" "model: openrouter/test/arbiter"
impl_model="$(jq -r '.models.implementer' "$repo/.agents/sdlc.json")"
(cd "$repo" && jq --arg m "$impl_model" '.models.arbiter = $m' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects models.arbiter matching implementer" "$out" "models.arbiter uses the implementer model"
(cd "$repo" && jq --arg m "$first_reviewer_model" '.models.arbiter = $m' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
out="$(cd "$repo" && PATH="$stubbin:$PATH" SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc doctor 2>&1 || true)"
assert_contains "doctor rejects models.arbiter matching a reviewer" "$out" "models.arbiter uses reviewer model"

# evidence.sh stays quiet on pass and tails on fail
repo="$(new_repo evidence-quiet)"
out_pass="$(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 quiet-ok -- bash -c 'echo SECRET_VERBOSE_LINE' 2>&1)"
assert_contains "evidence.sh prints PASS summary" "$out_pass" "evidence: PASS quiet-ok"
if printf '%s' "$out_pass" | grep -q "SECRET_VERBOSE_LINE"; then
  fail=$((fail + 1)); echo "FAIL: evidence.sh should not echo full stdout on pass"
else
  pass=$((pass + 1)); echo "ok: evidence.sh suppresses verbose stdout on pass"
fi
out_fail="$(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 quiet-fail -- bash -c 'echo BOOM_LINE; exit 3' 2>&1 || true)"
assert_contains "evidence.sh prints FAIL summary" "$out_fail" "evidence: FAIL quiet-fail"
assert_contains "evidence.sh tails log on failure" "$out_fail" "BOOM_LINE"

repo="$(new_repo evidence-env)"
(cd "$repo" && mkdir -p .runtime && printf 'SDLC_TEST_ENV=loaded\n' > .runtime/env.sh)
(cd "$repo" && bash .agents/pipeline/scripts/evidence.sh 1 env-check -- bash -c 'test "$SDLC_TEST_ENV" = loaded' >/dev/null 2>&1); code=$?
assert_eq "evidence.sh sources .runtime/env.sh" "$code" 0

repo="$(new_repo check-env)"
mkdir -p "$repo/.agents/checks" "$repo/.runtime"
printf 'CHK_ENV=yes\n' > "$repo/.runtime/env.sh"
cat > "$repo/.agents/checks/envcheck" <<'STUB'
#!/usr/bin/env bash
if [ "${CHK_ENV:-}" = yes ]; then printf '{"findings":[]}\n'; else printf '{"findings":[{"rule":"missing-env","file":"x","line":1}]}\n'; fi
STUB
chmod +x "$repo/.agents/checks/envcheck"
(cd "$repo" && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc check run --stage full --base HEAD --head HEAD --only envcheck >/dev/null 2>&1); code=$?
assert_eq "sdlc check run sources .runtime/env.sh" "$code" 0

# sdlc-agent visibility, subagent permissions, and dedicated implementation-planner + baseline.sh
repo="$(new_repo orch-baseline)"
(cd "$repo" && jq '.commands.unit = "true" | .models.implementationPlanner = "openrouter/test/plan-strong"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && SDLC_ROOT="$repo" .agents/pipeline/bin/sdlc render-agents >/dev/null 2>&1)
assert_contains "sdlc-agent is primary mode" "$(cat "$repo/.opencode/agents/sdlc-agent.md")" 'mode: primary'
assert_contains "sdlc-agent allows implementer subagent" "$(cat "$repo/.opencode/agents/sdlc-agent.md")" 'resource: "implementer"'
assert_contains "sdlc-agent allows batch-dependency-resolver subagent" "$(cat "$repo/.opencode/agents/sdlc-agent.md")" 'resource: "batch-dependency-resolver"'
assert_contains "implementer is hidden subagent mode" "$(cat "$repo/.opencode/agents/implementer.md")" 'mode: subagent'
assert_contains "implementer allows implementation-planner subagent" "$(cat "$repo/.opencode/agents/implementer.md")" 'resource: "implementation-planner"'
assert_contains "implementation-planner uses models.implementationPlanner" "$(cat "$repo/.opencode/agents/implementation-planner.md")" 'model: openrouter/test/plan-strong'
assert_contains "batch-dependency-resolver is subagent mode" "$(cat "$repo/.opencode/agents/batch-dependency-resolver.md")" 'mode: subagent'
out="$(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 2>&1)"; code=$?
assert_eq "baseline.sh without issue exits 0 on green unit command" "$code" 0
assert_eq "baseline.sh without issue writes .agent/baseline.json" "$(jq -r '.green' "$repo/.agent/baseline.json")" "true"
out="$(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 42 2>&1)"; code=$?
assert_eq "baseline.sh with issue exits 0 on green unit command" "$code" 0
assert_eq "baseline.sh with issue writes .agent/42/baseline.json" "$(jq -r '.green' "$repo/.agent/42/baseline.json")" "true"
(cd "$repo" && jq '.commands.unit = "false"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json)
out="$(cd "$repo" && bash .agents/pipeline/scripts/baseline.sh 2>&1 || true)"
assert_contains "baseline.sh reports pre-existing failure on red unit command" "$out" "pre-existing failure"
assert_eq "baseline.sh records green=false on failure" "$(jq -r '.green' "$repo/.agent/baseline.json")" "false"

# launch-ticket.sh prepares isolated worktree, refuses active run, records session, archives prior run
repo="$(new_repo launch-subagent)"
wt_root="$tmp/launch-wts"
out="$(cd "$repo" && WORKTREE_ROOT="$wt_root" bash .agents/pipeline/scripts/launch-ticket.sh 7 "Demo ticket" HEAD 2>&1)"; code=$?
assert_eq "launch-ticket.sh prepares worktree and exits 0" "$code" 0
assert_contains "launch-ticket.sh prints PREPARED summary" "$out" "PREPARED issue=7"
wdir="$(cat "$repo/.agent/7/worktree-path")"
assert_eq "launch-ticket.sh creates worktree directory" "$( [ -d "$wdir" ] && echo yes || echo no )" "yes"
assert_eq "launch-ticket.sh sets run.json status=running" "$(jq -r '.status' "$repo/.agent/7/run.json")" "running"
out="$(cd "$repo" && WORKTREE_ROOT="$wt_root" bash .agents/pipeline/scripts/launch-ticket.sh 7 "Demo ticket" HEAD 2>&1)"; code=$?
assert_eq "launch-ticket.sh refuses relaunch while status is running" "$code" 1
assert_contains "launch-ticket.sh refusal names running attempt" "$out" "already has a running attempt"
(cd "$repo" && bash .agents/pipeline/scripts/launch-ticket.sh --session 7 ses_test123 >/dev/null 2>&1); code=$?
assert_eq "launch-ticket.sh --session records subagent sessionID" "$code" 0
assert_eq "launch-ticket.sh --session updates run.json.session" "$(jq -r '.session' "$repo/.agent/7/run.json")" "ses_test123"
assert_eq "launch-ticket.sh --session writes session-id file" "$(cat "$repo/.agent/7/session-id")" "ses_test123"
(cd "$repo" && jq '.status = "aborted"' .agent/7/run.json > .agent/7/run.tmp && mv .agent/7/run.tmp .agent/7/run.json)
out="$(cd "$repo" && WORKTREE_ROOT="$wt_root" bash .agents/pipeline/scripts/launch-ticket.sh 7 "Demo ticket" HEAD 2>&1)"; code=$?
assert_eq "launch-ticket.sh archives stopped attempt and prepares fresh worktree" "$code" 0
assert_contains "launch-ticket.sh logs archived previous attempt" "$out" "archived the previous attempt"

# launch-ticket.sh resolves baseBranch from config and falls back to a local branch
repo="$(new_repo launch-basebranch)"
(cd "$repo" && jq '.baseBranch = "develop"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && printf 'develop only\n' > src/develop.txt && git add -A && git commit -qm develop-base && git branch develop HEAD)
develop_sha="$(git -C "$repo" rev-parse develop)"
out="$(cd "$repo" && WORKTREE_ROOT="$tmp/launch-basebranch-wts" bash .agents/pipeline/scripts/launch-ticket.sh 8 "Configured base" 2>&1)"; code=$?
assert_eq "launch-ticket.sh uses configured baseBranch when base omitted" "$code" 0
assert_eq "launch-ticket.sh checks out configured local base branch" "$(git -C "$(cat "$repo/.agent/8/worktree-path")" rev-parse HEAD)" "$develop_sha"
base_c0="$(git -C "$repo" rev-parse HEAD~1)"
(cd "$repo" && git update-ref refs/remotes/origin/develop "$base_c0")
out="$(cd "$repo" && WORKTREE_ROOT="$tmp/launch-basebranch-wts" bash .agents/pipeline/scripts/launch-ticket.sh 9 "Origin base" 2>&1)"; code=$?
assert_eq "launch-ticket.sh prefers origin/<baseBranch> when present" "$code" 0
assert_eq "launch-ticket.sh checks out origin/<baseBranch>" "$(git -C "$(cat "$repo/.agent/9/worktree-path")" rev-parse HEAD)" "$base_c0"

# environment roles: launch initializes configured roles; finish/abort teardown by role, never issue-as-PR
repo="$(new_repo env-roles)"
mkdir -p "$repo/.agents/adapters"
cat > "$repo/.agents/adapters/environment" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[ -n "${ENV_LOG:-}" ] && printf '%s\n' "$*" >> "$ENV_LOG"
cmd="${1:-}"; shift || true
case "$cmd" in
  capabilities) printf '%s\n' '{"capabilities":["init","provision","url","seed","wait-healthy","logs","teardown","lease","release","gc"]}' ;;
  provision|url) printf '%s\n' '{"url":"https://preview.example.test"}' ;;
  wait-healthy) printf '%s\n' '{"env":"preview","healthy":true}' ;;
  *) : ;;
esac
STUB
chmod +x "$repo/.agents/adapters/environment"
(cd "$repo" && jq '.environment.dev.mode = "compose" | .environment.preview.mode = "ephemeral" | .environment.preview.availableAt = "worktree" | .environment.preview.teardownOnFinish = true | .commands.unit = "true"' .agents/sdlc.json > .agents/sdlc.json.tmp && mv .agents/sdlc.json.tmp .agents/sdlc.json && git add -A && git commit -qm env-roles)
wt_root="$tmp/env-roles-wts"
log="$tmp/env-roles.log"
: > "$log"
out="$(cd "$repo" && ENV_LOG="$log" WORKTREE_ROOT="$wt_root" bash .agents/pipeline/scripts/launch-ticket.sh 21 "Env roles" HEAD 2>&1)"; code=$?
assert_eq "launch-ticket.sh initializes configured roles and exits 0" "$code" 0
assert_contains "launch initializes dev role when dev.mode != none" "$(cat "$log")" "init --role dev"
assert_contains "launch initializes preview role for worktree preview" "$(cat "$log")" "init --role preview"
wdir="$(cat "$repo/.agent/21/worktree-path")"
mkdir -p "$wdir/.agent/21"
printf '{"status":"ready","startedAt":"2026-01-01T00:00:00Z"}\n' > "$wdir/.agent/21/run.json"
: > "$log"
(cd "$repo" && ENV_LOG="$log" bash .agents/pipeline/scripts/finish-ticket.sh 21 >/dev/null 2>&1); code=$?
assert_eq "finish-ticket.sh mirrors and exits 0" "$code" 0
assert_contains "finish-ticket.sh tears down dev role by name" "$(cat "$log")" "teardown --role dev"
assert_contains "finish-ticket.sh tears down preview role by name" "$(cat "$log")" "teardown --role preview"
assert_not_contains "finish-ticket.sh does not pass issue id as PR to teardown" "$(cat "$log")" "teardown 21"
out="$(cd "$repo" && ENV_LOG="$log" WORKTREE_ROOT="$wt_root" bash .agents/pipeline/scripts/launch-ticket.sh 22 "Abort env" HEAD 2>&1)"; code=$?
assert_eq "launch-ticket.sh prepares second roleful ticket" "$code" 0
: > "$log"
(cd "$repo" && ENV_LOG="$log" bash .agents/pipeline/scripts/abort-run.sh 22 "stop" >/dev/null 2>&1); code=$?
assert_eq "abort-run.sh exits 0" "$code" 0
assert_contains "abort-run.sh tears down dev role by name" "$(cat "$log")" "teardown --role dev"
assert_contains "abort-run.sh tears down preview role by name" "$(cat "$log")" "teardown --role preview"
assert_not_contains "abort-run.sh does not pass issue id as PR to teardown" "$(cat "$log")" "teardown 22"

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
