# CI/CD contract

Canonical sources: `.agents/pipeline/contracts/manifest.md` (commands, tools,
gates), `.agents/pipeline/contracts/adapters.md` (ci adapter, `triggerModel`,
check heads), `.agents/pipeline/contracts/checks.md` (check plugins, `sdlc
check run`), `.agents/pipeline/contracts/ci-retries.md` (retries, escalation).
Secrets live in the provider's environment/secret store, never in the manifest
or the repository; each adapter documents the environment variables it reads.

## Project-specific notes

- <CI workflow paths, cache, required status checks, preview trigger notes>
