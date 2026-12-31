# FixIt Arena corrected feature-branch patch

Target branch: `feature/fixit-arena`. This archive is a corrected review draft of the earlier Arena patch. It is not a production release and does not apply any Supabase migration.

## Changes in this revision

- Removed direct authenticated table-write permissions for Arena membership, sessions, participants, question sets and answers. Game-state changes are routed through authenticated RPC functions so a browser client cannot directly write scores, answer counts, timer state or forfeits.
- Restricted direct table reads to the columns the client needs and limited session visibility to the owner or a participant. Invite codes are not granted for general client reads.
- Added explicit authenticated-user checks to privileged RPC paths.
- Enforced a maximum of two participants in a friend match, rejected self-acceptance, and serialised acceptance with a row lock.
- Snapshotted each participant's track when they join a session so changing membership later cannot change the match's question category.
- Enforced the full 50-second timeout on the server, added live friend-status polling in the client, and excluded a player who has already completed all questions from the offline-forfeit test.
- Made explicit friend cancellation close the match as forfeited and return the opponent as the winner.

## Apply in Termux

First confirm the intended branch and a clean working tree:

```bash
cd ~/fixit
git switch feature/fixit-arena
git status --short
```

Only extract if the working tree is clean. Then extract the corrected ZIP at the repository root:

```bash
unzip -o ~/storage/downloads/FixIt-Arena-Corrected-Patch.zip -d .
```

Review before staging:

```bash
git diff --check
git status --short
git diff -- src/App.tsx .github/workflows/deploy.yml
git diff -- supabase/migrations/20261231140000_create_fixit_arena.sql
```

Then run the project checks:

```bash
npm ci --no-audit --no-fund
npm run typecheck
npm run build
```

Do not apply the migration to production or merge to `main` at this stage. Do not commit until the build and the SQL review pass.

## Release gates still required

- Validate the migration against the current live Supabase schema and run Supabase security advisors. This archive was not connected to or applied against the production database.
- Test the SQL on a disposable/local Supabase database, including RLS and column-level grants. The current runtime environment did not have the Supabase CLI or PostgreSQL client, so database execution has not been verified here.
- Import the reviewed Arena question bank. This migration does not seed questions. Do not open a track until its question pool supports the daily and all allowed friend-match lengths.
- Test two real authenticated accounts for invite acceptance races, both-ready start, exact timeout, explicit cancellation, 15-second heartbeat forfeiture, mobile backgrounding, reconnect, and both players finishing at different times.
- Confirm the annual leaderboard aggregation and decide whether the previously requested weekly/monthly records and preserved personal bests are included in this release or a later phase.

The feature branch's CI workflow runs checks only. Production deployment remains restricted to `main`.
