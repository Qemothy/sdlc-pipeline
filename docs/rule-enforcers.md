# Rule → enforcer table

Every hard rule names the deterministic check that enforces it, or is explicitly
marked `judgement`. `scripts/check-rule-enforcers.sh` runs in CI: a row whose
enforcer path does not exist, or is not referenced by a test in `tests/`, fails.

| Rule | Enforcer | Notes |
|---|---|---|
| No suppressions, skipped tests, stubs or empty catches added | `scripts/quality-scan.sh` | prints file:line + rule only |
| No agent edits to its own rules (`.agents/**`, `.github/**`, `.opencode/**`) | `scripts/quality-scan.sh` | held for a human |
| No new `sleep()`/`waitForTimeout()` in tests; no removed assertions | `scripts/quality-scan.sh` | wait on a condition |
| No destructive migration statements or non-concurrent indexes | `scripts/quality-scan.sh` | expand/contract instead |
| No secrets in the diff | `scripts/security-scan.sh` | fallback patterns + gitleaks/Semgrep when installed; redacted |
| One dependency per change; no unreviewed install hooks | `scripts/dep-guard.sh` | bulk bumps refused |
| No raw colour literals or arbitrary pixel values in UI files | `scripts/ui-values.sh` | tokens only |
| Preview security headers and http→https redirect | `scripts/check-headers.sh` | scripted against the preview |
| Preview Core Web Vitals thresholds | `scripts/lighthouse-check.sh` | LCP ≤ 2500 ms, INP ≤ 200 ms, CLS ≤ 0.1 |
| Performance sample artifact is complete and honest | `scripts/check-perf-sample.sh` | ≥5 alternating runs, medians, limiter, verdict |
| Mandatory gates cannot be skipped; a preview skip is docs-only only | `scripts/gate.sh` | blocked, never skipped |
| Gates are stamped with real clock, head and artifacts | `scripts/gate.sh` | never typed by hand |
| Handoff re-verifies gates, deltas, rulings, scans and screenshots | `scripts/verify-handoff.sh` | no override |
| Every blocking review finding has a repro; all three families name the head | `scripts/verify-reviews.sh` | blocking row without Repro fails |
| Every AC in the ticket appears in the test report | `scripts/ac-trace.sh` | reads the ticket via the adapter |
| Skill frontmatter, size, gate call, script/contract references exist | `scripts/lint-skills.sh` | pipeline repo CI |
| Pipeline docs/scripts references resolve; no consumer leaks | `scripts/doc-check.sh` | pipeline repo CI |
| Gotcha entries name existing files/enforcers and do not rot | `scripts/gotchas.sh` | weekly housekeeping |
| Manifest has no unknown keys and required fields | `bin/sdlc` | typo fails instead of defaulting |
| Batch plan has no cycle, join, duplicate or out-of-batch edge | `scripts/validate-batch-plan.sh` | deterministic guards |
| Missing adapter fails closed | `bin/sdlc` | doctor and dispatch exit 2 |
| Reviewer independence, severity judgement, product taste | judgement | cold reviewers + human merge |
| Architecture and domain modelling quality | judgement | plan, review and ADRs |
