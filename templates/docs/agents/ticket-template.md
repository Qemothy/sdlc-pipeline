# Ticket template

The shape of an implementation ticket. Work-item authoring skills write this;
`sdlc-intake` refuses anything else.

```markdown
## Title
<verb + observable outcome>

## Spec
`docs/<file>.md §<section>` — point at the spec. Never restate it.

## Acceptance criteria
- [ ] AC1: <observable behaviour, using the glossary's vocabulary>
- [ ] AC2: ...
- [ ] ACn: <a denial: for `domain.isolation=tenant` the wrong tenant sees nothing; for org/user the wrong org/user or role gets nothing; write "None — isolation=none" when it does not apply>

## Out of scope
- <what this ticket deliberately does not do>

## Preview scenario
- Actors / boundaries: <roles and isolation-boundary fixtures (e.g. tenants/orgs/users), including a second boundary for the denial case when isolation is not none>
- Actors: <roles>
- Path: <exact clicks or requests>
- Expected: <what the human should see>

## Interaction performance
<required when the ticket changes a UI surface, a query/data path, or in-app
navigation; otherwise write "None — no UI, data-path, or navigation change".>
- Rendering: <mpa | spa | hybrid from .agents/sdlc.json — which meaning of
  navigation/pending feedback applies to this journey>
- Journeys: <user journeys this ticket affects>
- Budget: <declared budget from the project's quality.performance config / doc,
  or baseline + target if the budget is set by a measurement ticket>
- Guard: <deterministic test that fails on regression; note the CI or required
  preview check that runs it, plus the preview timing artifact if measured>

## Dependencies
- Blocked by #<n>

## Definition of Ready
- [ ] ACs are numbered, observable and testable
- [ ] Spec pointer names a real section
- [ ] Preview scenario names the actors and the path
- [ ] No open blockers
- [ ] Fits one run (≈ ≤ 400 changed lines)
- [ ] Interaction performance block filled when UI, a data path, or navigation changes
- [ ] Ready label applied
```

## Rules

- The ticket in the tracker **is** the work item. Never keep a local copy of the
  body; `.agent/<id>/` is run evidence, not a ticket.
- Every ticket has at least one **negative** criterion when it touches data
  behind `domain.isolation` (tenant, org or user). For a tenant boundary, "A
  second tenant sees nothing" is an AC, not a detail.
- Acceptance criteria describe behaviour a human can observe on the preview.
  "Refactor X" is not an AC.
- The ticket owns *what*; the spec owns *how the system behaves*. If the ticket
  needs a new decision, it is not ready — take it through sdlc-grilling first.
- A ticket that cannot fit one run is split; `sdlc-plan` enforces a 6-slice cap.
- UI, data-path, and in-app-navigation tickets must fill `## Interaction
  performance`; leaving it silent is a Definition of Ready failure.
