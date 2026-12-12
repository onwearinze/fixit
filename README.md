# FixIt Nigeria — Let's FixIt.

A mobile-first Progressive Web App for Nigerian communities to report, validate and prioritise shared local needs. FixIt connects verified community needs to government referrals and, where appropriate, donation-funded interventions by FixIt Foundation.

## Zero-cost development approach

- **Source control:** GitHub (free public repository).
- **Frontend hosting:** GitHub Pages (free for public repositories).
- **Backend:** Supabase Free plan (PostgreSQL, Auth, Storage, Row Level Security).
- **Frontend:** React + TypeScript + Vite.
- **PWA:** Web manifest and service worker.

Free tiers have quotas, inactivity/pause policies and changing terms. This project has no paid API dependency, but no provider guarantees unlimited free production service. Review current provider terms before public launch.

## What is included

- Responsive installable PWA shell.
- Community feed and searchable needs directory.
- Report submission with image evidence upload.
- Account registration and sign-in.
- Locality profile and verification flag.
- Database-enforced locality-matched support/challenge voting.
- Verification statuses and priority score view.
- Staff workspace for basic report review.
- Supabase schema, RLS policies, storage policies and vote RPC.
- GitHub Actions deployment to GitHub Pages.
- Demo preview data when Supabase is not configured.

## Important launch limitations

This is the first functional MVP foundation, not yet a fully operational national NGO case-management system. Before public production launch, complete the items in `docs/LAUNCH-CHECKLIST.md`, especially locality verification, multi-community voting, independent evidence review, challenge workflow, donation payment reconciliation, government referral workflows, audit logging, accessibility testing, security review and data-protection documentation.

The MVP intentionally does **not** accept or process donations. Do not collect donations through personal accounts. Payment processing should only be added after FixIt Foundation has its organisational governance, bank account, approved payment provider and financial controls in place.

## 1. Create the Supabase project

1. Create a free project at https://supabase.com.
2. In the SQL Editor, run `supabase/migrations/0001_initial.sql`.
3. In Authentication settings, configure the site URL and allowed redirect URLs for your GitHub Pages address and local development URL.
4. In Project Settings → API, copy the Project URL and anon/public key. Never put the `service_role` key in the frontend or GitHub Pages.
5. In Supabase Auth, configure email confirmation and password policies. Configure SMTP only if you have an approved provider; default email sending has limits.

## 2. Run locally

```bash
cp .env.example .env.local
# Set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY in .env.local
npm install
npm run dev
```

Open the Vite URL shown in the terminal. Without Supabase credentials, the app displays sample data; sign-in, submissions and voting require the backend.

## 3. Deploy to GitHub Pages

1. Create a **public** GitHub repository named `fixit` (or change the Vite base path in `vite.config.ts` and workflow if you choose another name).
2. Push this project to the repository's `main` branch.
3. In repository Settings → Pages, select **GitHub Actions** as the build and deployment source.
4. In Settings → Secrets and variables → Actions, add:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_ANON_KEY`
5. Push to `main`; the included workflow builds and deploys the PWA.
6. The expected URL is `https://YOUR-GITHUB-USERNAME.github.io/fixit/`.

If the repository name is not `fixit`, update `base` in `vite.config.ts` and `start_url`/`scope` in `public/manifest.webmanifest` accordingly.

## 4. Assign the first administrator

Register your own account through the app. Then, in the Supabase SQL Editor, run the following using your actual account email:

```sql
update public.profiles
set role = 'admin', locality_verified = true
where id = (select id from auth.users where email = 'YOUR-ADMIN-EMAIL');
```

Only trusted FixIt personnel should receive elevated roles. Do not expose the Supabase service-role key.

## 5. Locality verification

For initial testing, an administrator can verify a profile in Supabase:

```sql
update public.profiles
set locality_verified = true
where id = 'USER-UUID';
```

This is a manual testing operation, not a scalable identity verification process. Before public launch, implement a documented process involving evidence, community attestation and review. GPS alone is not sufficient proof of residence.

## 6. Voting rules

The `cast_need_vote` database function checks the authenticated profile, locality verification and exact state/LGA/community match. It allows one current vote per user per report; changing the vote updates the existing record. It rejects votes on closed reports. Never replace this server-side control with a frontend-only check.

## 7. Build checks

```bash
npm run typecheck
npm run build
```

## Project structure

```text
src/                 React application, types, demo data and styles
public/              PWA manifest, icons and service worker
supabase/migrations/ Database schema, RLS, RPC and storage policies
docs/                Product, operations and launch documentation
.github/workflows/   GitHub Pages deployment
```

## Security notes

- The Supabase anon key is designed for client-side use when RLS is correctly configured; the service-role key is secret and must never be shipped to the browser.
- The SQL migration enables RLS and scopes vote creation through a security-definer RPC.
- Review every RLS policy before production. The included starter profile policy should be tightened further before launch, especially around profile field changes and locality verification.
- Public report descriptions and community names must not contain personal data, allegations against identifiable people or sensitive details.
- Establish retention, moderation, appeal, incident-response and data-subject request procedures.

## Licence

Copyright © FixIt Foundation. Choose and add an open-source licence only after confirming the Foundation's ownership and intended reuse policy.

## Rewards and admin-security development release

The source includes a development-only rewards/profile and admin-security framework. Read `docs/REWARDS-AND-ADMIN-SECURITY-DEV-RELEASE.md` before using it. The new SQL migration is forward-only and has **not** been applied to Supabase. Do not deploy this source until a clean dependency install, typecheck, production build, migration review and acceptance testing have completed.


## Rewards and administrator security development work

The development branch now includes a rewards profile, opaque public FixIt IDs, qualifying-points calculations, idempotent internal points transfers (disabled by default), four-digit PIN setup/verification, TOTP administrator MFA, AAL2-gated admin RLS policies, feature-switch readiness checks, and audit history. The Solana token implementation is deliberately excluded. See `docs/REWARDS-AND-ADMIN-SECURITY-DEV-RELEASE.md` for scope, migration order, limitations and release checks.

This source package is not a production deployment. Do not apply its new Supabase migrations or push it until the migration review, clean dependency install, typecheck, build and security tests have passed.
