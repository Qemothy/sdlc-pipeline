# Credentials and environment checklist

The Foundation credentials audit fills this in for the consumer repository.
Never commit secret values; record only where a secret lives and who owns it.
This template is deliberately empty of account names, ids and tokens — those
belong to the consumer's own override of this file.

## Accounts and plans

| Item | Needed for | Status | Owner |
|---|---|---|---|
| <provider account / plan> | <capability> | <unknown / known / present> | <owner> |
| <package registry / API token> | <capability> | <unknown / known / present> | <owner> |

## Secrets and variables

| Name | Where | Used by |
|---|---|---|
| `<SECRET_NAME>` | `<environment or secret store>` | <stage> |

Local development uses an untracked env file; seeded users and passwords come
from the project's seed script and are synthetic, never production credentials.

## Agent toolchain

Record the verified versions of the tools an agent may call (package manager,
runtime, `gh`, `opencode`, `node`), the date verified, and the command output
that proved it.

## Audit result

Summarize what is confirmed, what is blocked on a credential, and how blocked
preview ACs are recorded (never approximated).
