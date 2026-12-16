#!/usr/bin/env bash
# Scaffolds a deterministic probe for one attack attempt.
# Usage: new-probe.sh <issue> <slug>
set -euo pipefail

issue="${1:?usage: new-probe.sh <issue> <slug>}"
slug="${2:?usage: new-probe.sh <issue> <slug>}"

dir=".agent/$issue/adversarial"
mkdir -p "$dir"

n="$(printf '%02d' $(( $(find "$dir" -maxdepth 1 -name '*.sh' 2>/dev/null | wc -l) + 1 )))"
file="$dir/$n-$slug.sh"

cat > "$file" <<'PROBE'
#!/usr/bin/env bash
# Attempt: <what you are trying to break>
# Family: <tenancy|input|state|money|time|files|limits>
# Expected: <the defended behaviour>
# Deterministic: fixed ids, fixed clock, no unseeded randomness.
set -euo pipefail

# 1. arrange fixtures (seeded tenant ids, tokens, ids from .agent/<issue>/intake.md)
# 2. send the request / run the command
# 3. assert. exit 0 when the system HELD, exit 1 when it BROKE.
#
# Example:
#   code=$(curl -s -o /tmp/body -w '%{http_code}' -H "Authorization: Bearer $OTHER_TENANT_TOKEN" "$BASE/api/v1/t/$OTHER_SLUG/patients")
#   cat /tmp/body
#   [ "$code" = "403" ] || { echo "expected 403, got $code"; exit 1; }
PROBE

chmod +x "$file"
echo "$file"
