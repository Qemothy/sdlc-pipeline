# Epic template

The shape of an epic issue. Epics are published as summaries; child tickets are
cut only when the epic is picked up, using `docs/agents/ticket-template.md`.
Every child must fit one agent run and carry behaviour + acceptance criteria +
a spec pointer; an epic never restates the spec.

```markdown
## Title
<outcome sentence: "A user can ...">

## Milestone
<milestone name>

## Outcome
<one sentence a human can verify. This is the epic's exit condition.>

## Scope
### In
- <capability, using CONTEXT.md vocabulary>
### Out
- <deliberate non-goal, or a pointer to the deferred list in docs/MVP.md>

## Child ticket areas
- <area of behaviour a child ticket will cover — not a ticket title>

## Dependencies
- Blocked by #<n>
- Blocks #<n>

## Exit criteria
- [ ] <observable end state>
- [ ] <a denial: the wrong isolation boundary (tenant/org/user) or role gets nothing, or "None — isolation=none">
- [ ] <verification: preview walk, automated check, or evidence>

## Preview scenario
- Actors / boundaries: <roles and isolation-boundary fixtures, including a second boundary for the denial case>
- Actors: <role A / role B / owner>
- Path: <exact clicks or requests>
- Expected: <what the human should see>

## Definition of Ready
- [ ] Outcome is one verifiable sentence
- [ ] Scope has explicit non-goals
- [ ] Child areas cover the scope with no orphan work
- [ ] Every dependency is a tracker edge
- [ ] Exit criteria are observable and include a denial
- [ ] Preview scenario names the actors and path
- [ ] Fits one milestone and one agent context per child
- [ ] No open product decision; if one exists, take it to sdlc-grilling first

## Notes
- <links to ADRs, research, prototypes, or measurements>
```

## Rules

- The published tracker issue is the canonical epic. `docs/EPICS.md` is a link
  index, not a copy; never keep a second epic body in the repo.
- An epic owns **why and when**; the spec owns **how the system behaves**; the
  child ticket owns **what changes now**.
- If the outcome needs a new product decision, the epic is not ready. Record the
  decision in an ADR or `docs/MVP.md` first.
- Every tenant-owned epic has at least one negative exit criterion: a second
  Tenant sees nothing.
- Do not create child tickets until the epic is picked up. The frontier is the
  set of children with no open blockers; publishing a speculative child is worse
  than leaving the area named.
