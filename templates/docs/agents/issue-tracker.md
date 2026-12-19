# Issue tracker contract

The `tickets` adapter behind `.agents/pipeline/bin/sdlc tickets <verb>` is the
only way the pipeline reaches the tracker. Canonical sources:
`.agents/pipeline/contracts/adapters.md` (verbs, Ticket JSON), `docs/agents/ticket-template.md`
(ticket shape), `.agents/sdlc.json` `.tickets` (labels, closing pattern).
The tracker owns scope and status; repository docs own behaviour and decisions.
The pipeline never mirrors ticket bodies into the repo and never closes a
ticket by hand.

## Project-specific notes

- <tracker workflow, label vocabulary, dependency conventions>
