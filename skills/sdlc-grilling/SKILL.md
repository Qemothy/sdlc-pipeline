---
name: sdlc-grilling
description: Grill the user relentlessly about a plan, decision, or idea. Use when the user wants to stress-test their thinking, or uses any 'grill' trigger phrases.
---

Interview the user relentlessly until you reach a shared understanding. Map this as a **design tree**: every decision branches into the decisions that hang off it.

Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled: the questions you can ask _now_ without guessing at answers you haven't heard yet. Ask the whole frontier in one round, then wait for the user's answers before the next round.

## Always ask with the interactive question tool

Use the OpenCode interactive question tool (`question`) for every round — never present a round as plain text. Put every question in the current frontier into a single `question` call (`questions: [...]`).

For each question:

- `header`: short label including the number, max 30 chars (e.g. `Q1 · Context`).
- `question`: the full question body, including all alternatives and trade-offs.
- `options`: 2–4 concrete choices. **The first option is your recommendation** and its label ends with `(Recommended)`. Put the trade-off in each option's `description`.
- Do not add a free-form option; the tool adds “Type your own answer” automatically. If the real answer is free-form, still offer 2–4 concrete options and let the user use that escape hatch.
- Set `multiple: true` only when the choices are genuinely non-exclusive.
- Phrase the options so choosing the recommended one is the “yes” path.

The tool blocks until the user answers. Do not proceed, act, or ask the next round until every answer is back. Do not restate the questions as plain text after the call.

If the `question` tool is unavailable in the current harness, fall back to this markdown format:

```
❓ **Q1** - **<question title>**: <question body>

➡️ <your recommended answer>

---

❓ **Q2** - **<question title>**: <question body>

➡️ <your recommended answer>
```

Each round the user answers reshapes the tree: settled decisions push the frontier outward and unblock questions that depended on them. Recompute the frontier and ask the next round. A question whose answer depends on another question still open in this round belongs to a _later_ round, not this one.

Finding _facts_ is your job, never the user's. When a frontier question needs a fact from the environment (filesystem, tools, etc.), dispatch a sub-agent to find it; don't ask the user for anything you could look up yourself. Don't block on it: a running exploration is an unsettled prerequisite, so only the questions downstream of it wait for the sub-agent to report; ask the rest of the frontier now. The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design tree visited, nothing left silently assumed. Do not act on it until the user confirms you have reached a shared understanding.
