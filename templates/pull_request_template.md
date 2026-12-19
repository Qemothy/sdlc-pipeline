## Summary

<!-- Smallest diagram, tree, or diff-sketch that explains the change. -->

Closes #<issue>
<!-- Required: verify-handoff.sh refuses a body without it. -->

## Stack

<!-- Stacked tickets only; "None" when standalone. Merge parents before children. -->

- **Depends on:** #<n> (branch `<branch>`)
- **Merge after:** #<n>
- **Merge with:** a merge commit

## Evidence

- **Before:** <screenshot, failing output, or command result>
- **After:** <screenshot, passing output, or command result>

```text
<command> → <summary of output>
```

## Rulings

<!-- Every Ruling: from .agent/<issue>/implement.md, with what it costs if wrong.
     Empty only when there are none; a ruling that dies with the workspace was
     a decision made in secret. -->

## Verify on preview

- **URL:** <preview url from the environment adapter>
- **Seeded actor / isolation boundary:**
- **Path:**
- **Expected:**
- **Screenshots:** `.agent/<issue>/evidence/…` (desktop, mobile)

## Performance / security evidence

- **Perf sample:** `.agent/<issue>/evidence/perf-sample.json` (validated by `check-perf-sample.sh`, judged against `.rendering` = mpa/spa/hybrid) or "none — no UI/data-path/navigation change"
- **Headers:** `check-headers.sh <url>` result (or "not run: <reason>")

## Not verified

<!-- Anything the gates did not cover. "None" is a claim. -->

## Merge Danger

**Door:** two-way | one-way

**Blast Radius:** <one word>

<!-- Potential ramifications if this is wrong. -->

## Review disagreements

<!-- From .agent/<issue>/reports/review.md. Empty only when there are none. -->
