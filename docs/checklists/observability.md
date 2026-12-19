# Observability checklist (diff-scoped)

Apply to any change that adds a request path, background job, integration or
failure mode. Not a whole-app audit.

- **Logs:** new failure paths log at the right level with structured fields
  (no PII, no secrets, no isolation-boundary ids in public logs); errors are actionable —
  what failed, which operation, correlation id.
- **Metrics:** a new endpoint or job has a counter/latency measure where the
  project already exports metrics; no new metric cardinality from user input.
- **Traces:** spans follow the existing boundary naming; an external call has a
  timeout and the timeout is visible as an error, not a hang.
- **Alerts:** a new critical path either inherits an existing alert or names
  the alert that catches its failure; the report records which.
- **Health:** the preview health payload stays non-sensitive (environment, PR
  identity, seed marker, provider modes).
- **Failures are observable in tests:** the error path asserted in a test also
  emits the log/metric the checklist claims.

Record the checklist result under `## Observability` in `.agent/<issue>/plan.md` or
`.agent/<issue>/reports/security.md`; "no new path" is a valid written result.
