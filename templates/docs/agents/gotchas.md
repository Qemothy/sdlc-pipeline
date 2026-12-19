# Gotchas

Mistakes agents made here, and the check that now prevents each one. A gotcha
that repeats should become a check, not another paragraph: same mistake twice →
add a check. Record entries with:

```sh
bash .agents/pipeline/scripts/gotchas.sh add "<what happened>" "<why>" "<what to do instead>" "<file>" [--check <enforcer path>]
```

`scripts/gotchas.sh check` fails when a referenced file or enforcer is missing,
or when an entry older than 90 days has no check.
