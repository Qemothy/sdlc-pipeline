# Credentials and environment checklist

The Foundation credentials audit fills this in. Never commit secret values;
record only where a secret lives and who owns it.

## Accounts and plans

| Item | Needed for | Status | Owner |
|---|---|---|---|
| Cloudflare account on **Workers Paid** | preview/prod Workers, Hyperdrive, Email Service | known: account exists, Workers Paid enabled (2026-12-12) | |
| Cloudflare API token (`Workers Scripts: Edit`, `Hyperdrive: Edit`, `Workers R2 Storage Write`, `Account Settings: Read`) | deploy/destroy, preview Hyperdrive and EU R2 bucket, seed photo upload | present as the preview environment secret `CLOUDFLARE_API_TOKEN` (2026-12-12); `Workers R2 Storage Write` recorded as needed by E4.1, not yet re-audited | |
| Neon account and preview organization (EU region) | preview Postgres (one project per PR, up to 10) | present (2026-12-12): organization `org-misty-river-23263664`, project `patient-band-95024429` reserved for the branch fallback | |
| Neon API key | per-PR projects, migrations, connection strings; creates and deletes them | present as the preview environment secret `NEON_API_KEY` (2026-12-12) | |
| GitHub repo `Qemothy/antidotum` + Actions | CI, previews, issue tracker | known | |
| `gh` CLI, authenticated | epic/ticket workflow | available (2.98.0, `Qemothy`) | |
| Stripe account, test mode | E8 checkout, webhooks, plan limits | known: test mode available (2026-12-12) | |
| Cloudflare Email sending domain | E9/E10 verification and lifecycle email | unknown | |
| SMS-fly account and sender name | E9/E10 OTP and SMS | unknown | |
| `antidotum.ai` DNS on Cloudflare | E10 production pilot | unknown | |
| R2 bucket (EU jurisdiction) and public CDN | E4 public images, E10 backups | per-preview EU bucket `antidotum[-pr-n]-images` provisioned/destroyed by `deploy:preview`/`destroy:preview` (E4.1); prod/CDN unknown | |
| Monitoring/alerting destination | E10 | decided: Cloudflare-only, no separate vendor (ADR-0032) | |

## Secrets and variables

| Name | Where | Used by |
|---|---|---|
| `CLOUDFLARE_API_TOKEN` | GitHub environment `antidotum-on-cf-workers-preview` | preview deploy/destroy |
| `CLOUDFLARE_ACCOUNT_ID` | GitHub Actions variable | CI |
| `NEON_API_KEY` | GitHub environment `antidotum-on-cf-workers-preview` | per-PR project create/delete, migrations, connection strings |
| `NEON_ORG_ID` | GitHub Actions variable | organization that owns each per-PR project |
| `NEON_PROJECT_ID` | GitHub Actions variable | branch-per-preview fallback when the 10-project cap is reached (not read by E1.4) |
| Hyperdrive connection string | Worker binding (`DB`) | all database traffic (tenant reads, Better Auth sessions, public clinic profile) |
| `BETTER_AUTH_SECRET` | Worker secret/var | sessions; the preview deploy derives it from `NEON_API_KEY` + the Neon project id, so no separate GitHub secret is needed |
| `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET` | Worker secret (test mode) | E8 |
| Email binding and from/reply-to address | Worker binding | E9 |
| `SMS_FLY_API_KEY`, sender name | Worker secret | E9 |
| R2 binding (`IMAGES`) | Worker binding; local simulation in Wrangler, preview bucket patched into built config | E4/E10 |
| R2 token scope | `Workers R2 Storage Write` on the preview Cloudflare token | preview deploy/destroy and seed photo upload |

Local development uses `.dev.vars` (gitignored) and the Docker Postgres from the
integration harness. Seeded users and passwords come from
`scripts/seed-preview`; they are synthetic and never production credentials.

## Agent PATH

The Foundation credentials ticket verifies:

- `bun` — `/usr/local/bin/bun` (1.4.5);
- `gh` — `/usr/local/bin/gh` (2.98.0), authenticated as `Qemothy`;
- `opencode` — `/usr/local/bin/opencode` (2.4.1);
- `node` — `/usr/local/bin/node` (24.10.0), matching `.node-version`.

Verified 2026-12-12: `format:check`, `lint`, `typecheck`, unit tests, and
`build` all pass from a non-interactive agent shell.

## Audit result

Updated 2026-12-12 (E1.4): Cloudflare (Workers Paid) and Stripe test mode are
available, the Cloudflare API token and Neon API key are stored on the preview
environment, and the Neon organization and project ids are repository variables,
so the preview database path is unblocked. Cloudflare Email sending domain,
SMS-fly, `antidotum.ai` DNS, and the R2 bucket remain unconfirmed. Preview ACs
that need a database now run against a real EU Neon project; anything still
credential-blocked is recorded rather than approximated.
