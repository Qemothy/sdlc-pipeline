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
- [ ] ACn: <a denial: the wrong tenant or role gets nothing>

## Out of scope
- <what this ticket deliberately does not do>

## Preview scenario
- Tenants: <slug(s), including a second tenant for the denial case>
- Actors: <roles>
- Path: <exact clicks or requests>
- Expected: <what the human should see>

## Dependencies
- Blocked by #<n>

## Definition of Ready
- [ ] ACs are numbered, observable and testable
- [ ] Spec pointer names a real section
- [ ] Preview scenario names the actors and the path
- [ ] No open blockers
- [ ] Fits one run (≈ ≤ 400 changed lines)
- [ ] Ready label applied
```

## Rules

- The ticket in the tracker **is** the work item. Never keep a local copy of the
  body; `.agent/<id>/` is run evidence, not a ticket.
- Every ticket has at least one **negative** criterion when it touches
  tenant-owned data. "A second tenant sees nothing" is an AC, not a detail.
- Acceptance criteria describe behaviour a human can observe on the preview.
  "Refactor X" is not an AC.
- The ticket owns *what*; the spec owns *how the system behaves*. If the ticket
  needs a new decision, it is not ready — take it through grilling first.
- A ticket that cannot fit one run is split; `sdlc-plan` enforces a 6-slice cap.
