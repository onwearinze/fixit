# FixIt 9ja Referral System and Profile Dashboard

## Included

- Random, anonymous `FX9-XXXXXXXXXXXX` referral codes generated per account.
- Referral links in the form `https://fixit9ja.org/?ref=FX9-XXXXXXXXXXXX`.
- Optional referral code during registration; a referral URL pre-fills the registration field.
- Referral qualification only when the referred profile reaches `locality_verified = true` and verification level `lga` or `community`.
- One-time 3-point referral award recorded in `community_points_ledger` with a unique idempotency key.
- Referred-account deletion sets the referral's `referred_user_id` to null; it does not delete the referral record or the referrer's reward ledger entry.
- Later locality changes do not downgrade a qualified referral.
- Only an AAL2 administrator can revoke an awarded referral. Revocation requires a reason, creates a negative ledger entry, and writes an admin audit record.
- User-facing expandable reward and referral summaries, anonymous code/link copy and native share controls.
- AAL2-only admin referral review queue.

## Migration

Apply `supabase/migrations/20261208013000_fixit_referral_system.sql` to the connected Supabase project before deploying the frontend. The migration is additive and also replaces `handle_new_user()` to capture optional email-signup referral metadata while preserving the existing profile and demographic creation behaviour.

## Accounting definitions

- **Total reward points:** net activity-earned points plus points received through transfers.
- **Total points earned:** activity ledger net, including referral awards and administrative referral reversals, excluding transfer-in and transfer-out rows.
- **Qualified reward points:** qualifying report points, permanent qualified referral awards/reversals, and qualifying transferred lots.
- **Points received via transfer:** incoming transfer ledger total.
- **Current points balance:** net sum of all ledger entries.
- **Qualified referrals:** referrals with status `qualified`.
- **Pending referrals:** referrals that have not yet reached LGA or Community verification.
- **Lost referrals:** referrals explicitly revoked by an administrator for suspected fraud. Account deletion or later locality-verification loss is not a revocation.

## Required release checks

1. Apply the migration in a staging Supabase project and inspect SQL execution results.
2. Create a new user with a valid referral link; confirm the code is prefilled and the referral is pending.
3. Repeat with manual code entry; confirm registration works with no code as well.
4. Confirm invalid codes are rejected without blocking signup when the field is blank.
5. Verify the referred account at LGA level; confirm exactly 3 points and one qualified referral.
6. Verify the referred account at Community level; confirm exactly 3 points and one qualified referral.
7. Change the referred user's locality after qualification; confirm the reward remains.
8. Delete a referred account after qualification; confirm the referrer still has the 3-point ledger award and qualified referral count.
9. Attempt self-referral and duplicate referral claims; confirm rejection/idempotency.
10. Attempt referral revocation as a normal user and as an admin without AAL2; confirm denial.
11. Revoke a test referral as an AAL2 admin with a reason; confirm the -3 ledger entry, lost count and audit record.
12. Confirm the reward breakdown and referral breakdown agree with the database ledger and referral records.
13. Test the desktop dashboard and installed PWA/mobile browser layout.

## Deployment status

Source changes are prepared in this development archive. The migration has not been applied to the live Supabase project, and no production deployment has been performed from this archive.
