# Check plugin contract

Deterministic enforcement is executable, not LLM judgement. A check is any
executable that inspects a commit range and prints findings:

```sh
<check> --base <sha> --head <sha>
```

- stdout is **one JSON value**: `{"findings":[{"rule":"...","file":"...","line":12,"severity":"error"}]}`.
  Optional fields: `detail`, `check` (the runner fills `check` with the
  executable basename).
- Diagnostics go to stderr.
- Exit codes: `0` clean (even if `findings` is empty), `1` findings, `2`
  tooling/configuration failure.
- Checks never print matched secret text; they print file/line/rule only.

## Locations

- Core checks: `.agents/pipeline/checks/*` (`quality-floor`, `security-scan`,
  `ui-values`, `dep-guard`).
- Stack-pack checks: `packs/<name>/checks/*`.
- Consumer checks: `.agents/checks/*` (owned by the repository; executable bit
  required). `sdlc doctor` fails on a non-executable consumer check.

`sdlc check run [--stage full|floor] [--base <ref>] [--head <ref>] [--only <name>]`
runs core, selected-pack and consumer checks together and aggregates their
findings. `verify-handoff.sh` re-runs the core floor and security checks at
handoff.

## Mappings

Path classes, suppression/assertion patterns, migration patterns and dependency
extractors come from resolved config (`sdlc config resolve`), never hardcoded in
core scripts. Resolution, pack layout and the portability rule live in
`docs/stack-packs.md`.
