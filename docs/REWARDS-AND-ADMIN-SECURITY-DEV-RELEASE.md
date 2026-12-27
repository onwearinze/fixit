# FixIt rewards and administrator security — merged development release

> **Status note — 27 December 2026:** This document records the earlier rewards/admin
> development overlay. Its original “local development package only” and “no migration
> applied” statements are historical snapshots and are superseded by `SOURCE-BASELINE.txt`.
> The current live state includes the earlier release work and completed Batch 0
> permanent badges. Batch 1 is described in `BATCH-1-REWARD-INTEGRITY-IMPLEMENTATION.md`
> and remains source-package-only until separately deployed.



**Source baseline:** `fixit-latest.zip` (the source currently live on GitHub and fixit9ja.org).
**Development overlay:** `fixit-rewards-admin-security-dev.zip`.
**Release state:** local development package only. No production changes have been made.

## Merge integrity

The development archive contains every file from the live archive. The updated source retains all live files and overlays the rewards/security changes. New files are limited to this release documentation, rewards admin controls, withdrawal PIN setup UI and forward-only Supabase migrations.

## Included in this release (Solana excluded)

### Rewards and qualifying points
- Profile displays earned points, current points balance, qualifying points and the qualifying badge.
- Qualification follows the report's current outcome:
  - Verified / verified-qualified: net report-linked points qualify for their original contributor.
  - Under review / submitted / other non-final outcomes: no report-linked points qualify.
  - Rejected: only the current challenger's net challenge points qualify. The existing award flow gives one point for the challenge and two additional points when the report is rejected, totalling three.
  - Rejected-report support reversals are normalised against the original support award so they cannot be transferred as if still available.
- The original ledger is preserved; qualification is derived from current report status and ledger provenance.
- Public badge sync uses qualifying points, including when a report status changes.
- Points transfers are idempotent, serialized across sender/recipient accounts, limited to qualifying balances and preserve the originating report and contributor.
- Transfer history shows direction, amount, timestamp, counterparty public ID and short reference.
- Transfers are OFF by default and require both the public-ID feature and the transfer feature to be enabled, with the emergency stop disabled.

### Public FixIt ID and privacy
- Each profile receives a random 16-character hexadecimal public ID.
- IDs are not sequential and do not expose email, phone number or the database UUID.
- IDs are generated server-side and protected against user edits.
- Users can copy and share their ID to receive internal FixIt points.

### PIN security
- Profile includes four-digit PIN setup/reset.
- PIN is hashed server-side using bcrypt through pgcrypto; plaintext is not stored in a table or audit record.
- Setup/reset requires a verified email and a recent authentication timestamp (within 10 minutes).
- Verification is rate-limited by a five-failure / 15-minute lockout and security events are recorded.
- The PIN verification RPC is present for a future withdrawal operation.
- **No withdrawal operation is implemented or enabled in this release.** The withdrawal-PIN feature switch remains OFF / not ready. PIN setup is not a promise that withdrawals are available.

### Administrator authenticator and feature controls
- Admin workspace is gated behind Supabase TOTP MFA and AAL2.
- Compatible authenticator apps include Google Authenticator, Microsoft Authenticator, 1Password and other TOTP apps.
- AAL2 is checked by the feature-switch RPC, relevant RLS policy branches and the legacy admin RPCs that perform report deletion, poll deletion, volunteer application review, Government Representative application review and admin poll-results access.
- Feature switches are stored in the database, are backend-enforced and have an implementation-readiness check.
- Switch changes are audited with actor, key, old value, new value and timestamp.
- Admin UI displays recent switch audit history after AAL2.
- Emergency stop is ON by default. Points transfers are OFF by default.
- Solana conversion, FIX transfers, wallet connection and external token withdrawal switches are hidden from this release and are hard-blocked from activation in the database function. The FixIt Token profile card remains informational only: zero balance, no ticker, no monetary-value claim.

### Preserved live functionality
The archive is based on the current live ZIP, not a replacement application. Existing reports, voting, GovRep, volunteer, donation, profile, locality, admin operations, privacy, terms, cookies, deployment workflow and all other source files from `fixit-latest.zip` are retained.

## Important limitations / validation status

1. No migration has been applied to Supabase. The two new migrations are forward-only and require review against the live schema in a separate development Supabase project first.
2. `npm ci` did not complete within the available execution window. The subsequent full TypeScript check failed because the partial dependency tree lacked required type definitions. A syntax-only TypeScript/TSX transpilation check passed for the four changed React files, but a successful project typecheck or production build is **not** claimed.
3. The SQL has not been executed against PostgreSQL. Review enum/table/column names, RLS policy rewrite behaviour, grants and function signatures in a development database before any push.
4. AAL2 policy hardening updates existing `is_admin()` policy branches and explicit legacy admin RPCs in the current migration set. A final database catalogue audit is still required to identify any administrative operation implemented outside those paths (including any admin-only Edge Functions or service-role workflows).
5. Supabase TOTP recovery codes are not generated by this app. Before mandatory rollout, adopt an owner-controlled break-glass process: verify the administrator through an independent channel, obtain a second authorised approver, record the incident, revoke the lost factor/session, require a new authenticator enrolment and retain the recovery audit. Never let an administrator disable their own required factor through the normal app UI.
6. The PIN is only an additional user confirmation factor. It is not a replacement for account authentication or admin MFA. No internal withdrawal endpoint is enabled here.
7. The 16-character public IDs are generated when the migration runs; all existing IDs are refreshed once by the migration. Users should be told to share the newly assigned IDs only after migration and release.
8. Transfer operations are disabled by default. Before enabling, test status changes, vote changes, support reversals, challenger qualification, cross-account transfers, concurrent transfers, duplicate request retries, insufficient balance, account deletion and audit history.
9. The Solana token framework, treasury, wallet connection, conversion snapshots, issuance, FIX ledger and external withdrawals are explicitly excluded and deferred until after this release.

## Required release verification

- Create a disposable Supabase development project with a schema matching the live project.
- Apply the migration files in order and inspect the resulting schema, grants, RLS policies and function signatures.
- Test the qualifying-point matrix across report status changes and vote changes.
- Test transfer idempotency, concurrency, provenance, rejected-report qualification and balances.
- Test PIN creation, reset, correct/incorrect verification, five-failure lockout and verified-email/recent-auth requirements.
- Test TOTP enrolment, challenge, verification, AAL2 expiry, recovery process and admin/non-admin access boundaries.
- Run `npm ci`, `npm run typecheck`, `npm run build` and `git diff --check` in a clean environment.
- Only after every check passes, produce the push-ready ZIP. Do not apply migrations to production or deploy without explicit approval.
