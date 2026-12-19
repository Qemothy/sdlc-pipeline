# Stack packs and the config resolver

Core scripts are stack-independent. Path classes, suppression/assertion
patterns, migration detectors, dependency extractors and suggested commands live
in data files:

```text
config/core-defaults.json     language-neutral defaults
packs/<name>/pack.json        one stack pack (data + optional extractor scripts)
.agents/sdlc.json             consumer manifest (overrides)
```

Resolution: `core <- selected packs (stack.packs) <- manifest`. Pack arrays
(paths, suppressions, assertions, migration patterns) concatenate; the manifest
replaces arrays it declares and overrides scalars. Inspect the result with:

```sh
.agents/pipeline/bin/sdlc config resolve
.agents/pipeline/bin/sdlc config explain .paths.tests
```

## Shipped packs

| Pack | Adds |
|---|---|
| `typescript` | TS/JS source + test layouts, suppression patterns, strict-TS patterns, suggested commands, fixture `conformance/fixtures/stacks/spa-ts` |
| `node` | npm/package.json dependency extractor, lockfiles, fixture `spa-ts` |
| `react-spa` | component/style UI paths, fixture `spa-ts` |
| `vanilla-js` | static browser JS/CSS UI paths, fixture `django` |
| `postgres` | SQL migration globs, destructive/non-concurrent index patterns, fixture `spa-ts` |
| `python` | Python source/tests/pytest layout, noqa/type-ignore/skip patterns, pyproject + uv/pip extractor, fixture `django` |
| `django` | Django template UI paths, migrations, RemoveField/RenameField detectors, suggested management commands, fixture `django` |
| `go` | Go source/tests, `go.mod` extractor, suggested commands, fixture `go` |
| `rust` | Rust source/tests, `Cargo.toml` extractor, suggested commands, fixture `rust` |

Each pack JSON has a `fixture` pointer; CI's stack tests exercise the Django and
TypeScript-SPA fixtures (and dependency extractors for Python/Go/Rust).

## Adding a pack

1. Create `packs/<name>/pack.json` with `paths`, `suppressions`, `assertions`,
   `migrations`, optional `dependency.extractor`, optional `checks`, and
   `suggestedCommands`; add a fixture repository under
   `conformance/fixtures/stacks/<fixture>` and reference it in `fixture`.
2. Dependency extractors follow `packs/<name>/deps.sh <root> <base> <head>` and
   print `{added, removed, upgraded, installHooks, manifestsChanged,
   lockfilesChanged}`.
3. Never add language extensions or toolchain names to core scripts/checks;
   `scripts/check-portability.sh` fails CI if one slips in. Deliberate bridge
   lines carry `portability-allow`.
4. `sdlc init --packs <a,b>` scaffolds suggested commands into a new manifest.
