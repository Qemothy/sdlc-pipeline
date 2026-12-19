# Stage addenda

Every `sdlc-<stage>` skill reads `docs/agents/stages/<stage>.md` when it exists
and treats it as repository-specific rules for that stage. Core skills stay
stack-agnostic; put repo vocabulary and procedures here instead of overriding
the whole skill.

Example (`docs/agents/stages/implement.md`):

```markdown
- Tests use the repository's own test base class; run one module first.
- Follow the repository skill named in `agents.extraSkills` before editing.
```

Keep an addendum short and actionable. A deterministic rule belongs in a
`.agents/checks/*` plugin or a stack pack, not in prose.
