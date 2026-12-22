# Rule → enforcer table

Every hard rule names the deterministic check that enforces it, or is explicitly
marked `judgement`. `scripts/check-rule-enforcers.sh` runs in CI: a row whose
enforcer path does not exist, or is not referenced by a test in `tests/`, fails.

| Rule | Enforcer | Notes |
|---|---|---|
| No suppressions, skipped tests, stubs or empty catches added | `scripts/quality-scan.sh` | policy + patterns come from resolved stack packs; `quality.allowedSuppressions` exceptions are by pack id/code and comment |
| No agent edits to its own rules (`.agents/**`, `.github/**`, `.opencode/**`, protected files) | `scripts/quality-scan.sh` | default `governance.ruleEdits=forbid` fails; `flag-for-human` reports `rule-edit-for-review` and handoff labels the PR |
| No new `sleep()`/`waitForTimeout()` in tests; no removed assertions | `scripts/quality-scan.sh` | wait on a condition; assertion patterns come from packs |
| No destructive migration statements or non-concurrent indexes | `scripts/quality-scan.sh` | migration paths and detectors come from packs (SQL, Django RemoveField/RenameField) |
| No secrets in the diff | `scripts/security-scan.sh` | fallback patterns + gitleaks/Semgrep when installed; redacted; lockfiles from resolved `paths.lockfiles` |
| One dependency per change; no unreviewed install hooks or lockfile-only changes | `scripts/dep-guard.sh` | stack-pack extractors normalize npm/uv/pip/go/cargo into one shape |
| No raw colour literals or arbitrary pixel values in UI files | `scripts/ui-values.sh` | UI paths from resolved `paths.ui` (components, styles, templates, static JS via packs) |
| Preview security headers and http→https redirect | `scripts/check-headers.sh` | scripted against the preview |
| Preview Core Web Vitals thresholds | `scripts/lighthouse-check.sh` | LCP ≤ 2500 ms, INP ≤ 200 ms, CLS ≤ 0.1 |
| Preview health identity (`env`, `head`, `seedMarker`, `providerModes`) | `scripts/check-preview-health.sh` | head must match the ticket head |
| Performance sample artifact is complete and honest | `scripts/check-perf-sample.sh` | ≥5 alternating runs, medians, limiter, verdict |
| Mandatory gates cannot be skipped; every skip needs a reason | `scripts/gate.sh` | blocked, never skipped; profile defaults disable inapplicable stages with a recorded reason |
| Gates are stamped with real clock, head and artifacts | `scripts/gate.sh` | never typed by hand |
| Handoff re-verifies gates, deltas, scans and screenshots | `scripts/verify-handoff.sh` | no override |
| Every blocking review finding has a repro; at least `minReviewers` configured reviewer families name the head | `scripts/verify-reviews.sh` | blocking row without Repro fails; all configured families are dispatched, missing families are reported |
| Audit and review rounds are bounded deterministically by immutable plan complexity (`simple=1`, `medium=2`, `complex=3`) | `scripts/review-round.sh` | `gate.sh plan pass --complexity` stamps immutable `run.json.complexity`; `gate.sh` caps audit waves and `review-round.sh` caps review rounds |
| Every AC in the ticket appears in the test report | `scripts/ac-trace.sh` | reads the ticket via the adapter |
| Skill frontmatter, size, gate call, script/contract references exist | `scripts/lint-skills.sh` | pipeline repo CI |
| Pipeline docs/scripts references resolve; no consumer leaks | `scripts/doc-check.sh` | pipeline repo CI |
| Stack-independent core scripts hardcode no source extension or toolchain name | `scripts/check-portability.sh` | patterns belong in config/packs; deliberate bridge lines carry `portability-allow` |
| Gotcha entries name existing files/enforcers and do not rot | `scripts/gotchas.sh` | weekly housekeeping |
| Manifest has no unknown keys, required command categories/packs/models validate | `bin/sdlc` | typo, unknown pack, missing category without waiver, reviewer diversity and tool probes fail |
| Check plugins follow the findings contract and aggregate | `bin/sdlc` | `sdlc check run` runs core, pack and `.agents/checks/*`; invalid JSON or tooling exit 2 fails closed |
| Batch plan has no cycle, join, duplicate or out-of-batch edge | `scripts/validate-batch-plan.sh` | deterministic guards |
| Missing adapter fails closed | `bin/sdlc` | doctor and dispatch exit 2 |
| Reviewer independence, severity judgement, product taste | judgement | cold reviewers + human merge |
| Architecture and domain modelling quality | judgement | plan, review and ADRs |
