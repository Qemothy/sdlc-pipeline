# Verification map

A persistent, per-repo map of how to prove this instance is healthy. Update it
in the same PR that changes what it describes; the drift check flags files it
covers that changed after its last sync commit.

## Feature map

| Surface / journey | Entry point | Healthy looks like | Read-only check command |
|---|---|---|---|
| <feature> | <route / module> | <observable outcome> | <command> |

## Health checks

- **Read-only only.** Checks never mutate data, send email, or charge money.
- **Per actor.** List the actor each check runs as, including a denial check
  where the second `domain.isolation` boundary (tenant/org/user) or lower role
  must see nothing.
- **Last synced:** `<commit sha>` — bump when the covered files change.

## Drift rule

If a file under a feature's entry point changed after **Last synced**, update
this map or its check in the same diff. A check that no longer matches the
feature is a stale verification, not evidence.
