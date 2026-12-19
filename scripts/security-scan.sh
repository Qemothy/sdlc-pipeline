#!/usr/bin/env bash
# Diff security scan: secret patterns on added lines, plus optional gitleaks
# and Semgrep when installed. Findings print file:line and rule only — matched
# values are never printed (they are redacted by construction).
#
# Usage: security-scan.sh [base-ref]
# Exit: 0 clean, 1 findings, 2 tooling failure or incomplete scan.
# Policy: an installed scanner that fails to run is a tooling failure, never a
# silent pass (fail closed).
set -euo pipefail

root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
manifest="$root/.agents/sdlc.json"
if ! command -v jq >/dev/null 2>&1; then
  echo "security-scan: jq is required" >&2
  exit 2
fi
if ! command -v git >/dev/null 2>&1; then
  echo "security-scan: git is required" >&2
  exit 2
fi

base_branch="main"
semgrep_config=""
if [ -f "$manifest" ]; then
  base_branch="$(jq -r '.baseBranch // "main"' "$manifest")"
  semgrep_config="$(jq -r '.quality.semgrepConfig // empty' "$manifest")"
fi
base="${1:-}"
if [ -z "$base" ]; then
  base="$(git merge-base "origin/${base_branch}" HEAD 2>/dev/null || git merge-base "${base_branch}" HEAD 2>/dev/null || true)"
fi
[ -n "$base" ] || { echo "security-scan: cannot resolve a base ref" >&2; exit 2; }
git rev-parse --verify --quiet "${base}^{commit}" >/dev/null || {
  echo "security-scan: base '$base' is not a commit" >&2
  exit 2
}

fail=0

# 1. Secret patterns on added lines (fallback scanner, always available).
secret_re='AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|-----BEGIN ([A-Z ]+ )?PRIVATE KEY-----|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{20,}|sk_live_[A-Za-z0-9]{16,}|rk_live_[A-Za-z0-9]{16,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|(password|passwd|secret|api[_-]?key|token)[[:space:]]*[:=][[:space:]]*["'"'"'][^"'"'"'[:space:]]{12,}["'"'"']'
secret_hits="$(git diff --unified=0 "$base"...HEAD -- . ':!*.lock' ':!package-lock.json' ':!pnpm-lock.yaml' |
  awk '
    /^\+\+\+ b\// { file = substr($0, 7); next }
    /^@@ / {
      if (match($0, /\+[0-9]+/)) line = substr($0, RSTART + 1, RLENGTH - 1) + 0
      next
    }
    /^\+/ && !/^\+\+\+/ {
      if (tolower($0) ~ /gitleaks:allow|pragma: allowlist secret|example|placeholder|dummy/) { line++; next }
      print file "\t" line "\t" substr($0, 2)
      line++
    }
  ' | grep -E "$secret_re" || true)"
if [ -n "$secret_hits" ]; then
  fail=1
  printf '%s\n' "$secret_hits" | while IFS=$'\t' read -r file line _; do
    printf 'security-scan: secret-pattern %s:%s\n' "$file" "$line"
  done
fi

# 2. gitleaks, when installed. Runs on the working tree; --redact keeps secrets
# out of output. A non-zero exit other than findings is a tooling failure.
if command -v gitleaks >/dev/null 2>&1; then
  set +e
  gitleaks detect --source "$root" --redact --no-banner --log-opts "${base}..HEAD" >/dev/null 2>&1
  code=$?
  set -e
  if [ "$code" -ne 0 ] && [ "$code" -ne 1 ]; then
    echo "security-scan: gitleaks failed with exit $code (incomplete scan)" >&2
    exit 2
  fi
  if [ "$code" -eq 1 ]; then
    echo "security-scan: gitleaks found secrets in ${base}..HEAD (values redacted)" >&2
    fail=1
  fi
fi

# 3. Semgrep, when installed and a config is configured (or auto mode).
if command -v semgrep >/dev/null 2>&1; then
  set +e
  if [ -n "$semgrep_config" ]; then
    (cd "$root" && semgrep scan --config "$semgrep_config" --error --quiet --severity ERROR) >/dev/null 2>&1
  else
    (cd "$root" && semgrep scan --config auto --error --quiet --severity ERROR) >/dev/null 2>&1
  fi
  code=$?
  set -e
  if [ "$code" -ne 0 ] && [ "$code" -ne 1 ]; then
    echo "security-scan: semgrep failed with exit $code (incomplete scan)" >&2
    exit 2
  fi
  if [ "$code" -eq 1 ]; then
    echo "security-scan: semgrep reported error-severity findings" >&2
    fail=1
  fi
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi

echo "security-scan: clean (fallback patterns: yes; gitleaks: $(command -v gitleaks >/dev/null && echo yes || echo skipped); semgrep: $(command -v semgrep >/dev/null && echo yes || echo skipped))"
