# FixIt 9ja email branding and locality push reminders

This patch changes the existing engagement email templates, expands locality reminder eligibility to every unverified account with service-email reminders enabled, and adds opt-in browser push subscriptions.

## What is included
- Shared FixIt 9ja email banner using `https://fixit9ja.org/fixit-logo.png` and the exact line `Let's FixIt, 9ja.`
- Email footer line: `Help bring development to the community where you live.`
- Branded administrator test email, weekly participation reminders, locality reminders and inactivity warnings.
- Detailed locality verification instructions in the locality reminder email.
- Locality email reminders remain limited to four, at least seven days apart, and respect the existing participation-email unsubscribe setting.
- Browser push opt-in control in the user's Profile page, push handling in the existing service worker, and a server-side sender using VAPID.
- Push reminders target unverified users who have subscribed on that device; up to four, at least seven days apart. Expired subscriptions are removed automatically.

## Required deployment configuration

1. Apply `supabase/migrations/20261212040000_fixit_web_push_reminders.sql` to the existing Supabase project.
2. Generate a VAPID key pair on a trusted machine with Node/npm and `web-push` installed:
   `npx web-push generate-vapid-keys`
3. Set these Supabase Edge Function secrets (use the generated values; never commit the private key):
   - `VAPID_PUBLIC_KEY`
   - `VAPID_PRIVATE_KEY`
   - `VAPID_SUBJECT=mailto:noreply@fixit9ja.org`
   Existing `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `FIXIT_ENGAGEMENT_CRON_SECRET` and `RESEND_API_KEY` remain required as before.
4. Set `VITE_VAPID_PUBLIC_KEY` to the matching public key in the frontend build environment / local `.env` before building. This key is public; the private key must never be placed in the frontend.
5. In Supabase Dashboard → Authentication → Email Templates, apply all six branded templates from `supabase/email-templates/` using the subjects in `AUTH-EMAIL-TEMPLATES.md`. This is a dashboard action; it is not applied by a SQL migration or GitHub Pages deployment.
6. Deploy the updated Edge Functions `engagement-emails` and `engagement-email-test` to Supabase.
7. Build and deploy the frontend through the existing GitHub Actions workflow.
8. Test signup confirmation, password recovery, email change, engagement test email and browser push with an administrator account first. Open My Profile, enable push notifications, and confirm the browser permission prompt. Then trigger the existing engagement-email cron endpoint using its existing secret and inspect the function result/logs.

## Operational notes
- Push reminders are sent by the existing engagement email scheduler. A user must open FixIt, sign in, and explicitly enable notifications on each device/browser.
- Email reminders are sent only when the existing engagement-email preference is enabled and the user has not unsubscribed. Push consent is separate and explicit.
- The current app uses client-side routing. Notification clicks open the profile section.
- Supabase Auth confirmation/password-reset templates are managed separately in Supabase Auth settings; these two Edge Function templates do not change those dashboard-managed messages.
- No reminder is sent merely by applying the migration or deploying the code. The existing scheduled engagement function must run.


## Authentication email branding

Supabase Auth confirmation, invite, magic-link, email-change, password-reset and reauthentication emails are dashboard-managed. Their branded HTML files are included in `supabase/email-templates/`; apply them manually as described in `AUTH-EMAIL-TEMPLATES.md`. The email HTML does not configure SMTP delivery.
