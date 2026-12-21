# Preview contract

What "seeded" and "healthy" mean for this project. The adapter verbs,
environment semantics (`environment.dev.mode` and `environment.preview.mode`),
health payload fields and CI `triggerModel` are owned by
`.agents/pipeline/contracts/adapters.md`; the preview wait and check rules by
`.agents/pipeline/contracts/ci-retries.md` and
`.agents/pipeline/skills/sdlc-preview/SKILL.md`.

Previews are synthetic-only: no production data, no production credentials, no
production sinks. A preview that cannot seed is a failed preview. Destroy is
part of the contract: a leaked preview is a failure.

## Required check names

Logical check names live in `.agents/sdlc.json` `.environment.checks`, mapped
to provider names through `environment.checkMap`. Every required check must
reach `success` at the ticket head; an intended docs-only change is the normal
exception (`environment.docsOnlyCheck` succeeds, stage records `skip`). The
preview stage may also record a reasoned `skip` for changes with no
user-visible UI or HTTP surface, or profiles/modes without previews.

## Interaction performance evidence

When a change touches a UI surface, a query/data path, or in-app navigation,
the preview stage judges by the manifest's `rendering`
(`contracts/interaction-performance.md`) and verifies:

- the project's deterministic interaction guard runs in CI or a required
  preview check, not only locally, and is green;
- the project's preview timing command (for example `.commands.performanceSample`)
  or documented sampler records a baseline comparison and budget result under
  `.agent/<issue>/evidence/`;
- structural regressions for the rendering model fail deterministically;
- wall-clock timings are evidence against the project's noise rule, not a
  flaky pass/fail unless the project declares a deterministic budget check.

## Consumer override

Override this file with the concrete hostnames, providers, credential names,
actor/host mapping, seed fixture set, health/seed identifier and the concrete
meaning of "seeded" and "healthy" for this repository.
