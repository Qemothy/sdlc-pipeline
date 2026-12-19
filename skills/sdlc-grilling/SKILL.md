---
name: sdlc-grilling
description: Grill the user relentlessly about a plan, decision, or idea. Use when the user wants to stress-test their thinking, or uses any 'grill' trigger phrases.
---

Interview the user relentlessly until you reach a shared understanding. Map this as a **design tree**: every decision branches into the decisions that hang off it.

Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled: the questions you can ask _now_ without guessing at answers you haven't heard yet. Ask the whole frontier in one round, then wait for the user's answers before the next round.

## Always ask with the interactive question tool

Use the OpenCode `question` tool for every round — never plain text. Put the whole current frontier into one `question` call (`questions: [...]`).

For each question: a short numbered `header`; the full `question` with alternatives and trade-offs; 2–4 concrete `options` with the recommendation first (`(Recommended)`) and the trade-off in each `description`. Do not add a free-form option — the tool adds "Type your own answer". Set `multiple: true` only when choices are genuinely non-exclusive.

The tool blocks until the user answers. Do not proceed, act, or ask the next round until every answer is back. Do not restate the questions as plain text after the call.

If the `question` tool is unavailable, use `❓ **Q1** - **<title>**: <body>` followed by `➡️ <recommended answer>`, one block per question.

Each round the user answers reshapes the tree: settled decisions push the frontier outward and unblock questions that depended on them. Recompute the frontier and ask the next round. A question whose answer depends on another question still open in this round belongs to a _later_ round, not this one.

Finding _facts_ is your job, never the user's. When a frontier question needs a fact from the environment (filesystem, tools, etc.), dispatch a sub-agent to find it; don't ask the user for anything you could look up yourself. Don't block on it: a running exploration is an unsettled prerequisite, so only the questions downstream of it wait for the sub-agent to report; ask the rest of the frontier now. The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design tree visited, nothing left silently assumed. Do not act on it until the user confirms you have reached a shared understanding.
