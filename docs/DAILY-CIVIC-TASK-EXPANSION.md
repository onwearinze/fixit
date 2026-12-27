# Daily Civic Tasks Expansion — Implementation Notes

## Scope
This update extends the existing Batch 1 Daily Civic Tasks system from seven to
18 activity types. The database continues to select exactly three tasks globally
for each Africa/Lagos (WAT) calendar day. Existing stored selections are not
changed by the migration.

## New activities
- Visit the About page
- Add a profile image
- Enable Push notifications
- Open Explore
- Enable 2FA Authentication
- Watch a video guide (at least 80% of one published guide)
- Visit Complete Guide page
- Get locality verified
- Update your gender
- Add date of birth
- Vote in a poll

## Automatic completion
When one of the following appears in the daily selection, the backend checks
the saved account state and completes it without requiring the user to repeat
the action: profile image, push subscription, verified TOTP factor, locality
verification, saved gender, and private date of birth.

Page visits are recorded using authenticated RPCs and WAT dates. Poll votes are
validated from the committed ballot row. Video progress is tracked through the
Vimeo Player API; the browser accumulates actual forward playback progress,
ignoring seek jumps, and the server enforces the 80% threshold plus a minimum
elapsed-time check and a maximum 2x playback-rate bound.

## Privacy
Date of birth is stored in `private.fixit_user_birth_dates`, not in `public.profiles`.
Only the authenticated account owner can read or update it through dedicated
security-definer RPCs. The private proof and video-session tables have RLS enabled
and direct table privileges revoked.

## Rewards
The existing point order remains 1, 2 and 3 points for the first, second and
third completed task, respectively, with a maximum of six points per WAT day.
The existing streak logic, badge permanence, and points ledger remain unchanged.

## UI and assets
- Rewards-only visual styling is scoped to `.daily-civic-rewards` and `.dcr-*`.
- Established FixIt navigation, branding and other screens are not redesigned.
- 18 individual task icons are installed under `public/assets/daily-tasks/`.
- Supporting illustrations are installed under `public/assets/rewards/`.
- All supplied PNG files retain their RGBA transparency.

## Supabase deployment record
- Migration: `20261227195906_fixit_daily_civic_task_expansion.sql`
- Supabase project: `ebfjtsswpxlgciozllsg`
- Ledger version: `20261227195906`
- Status: APPLIED and verified. Never apply this migration a second time.
- Batch 1 remains recorded as `20261227150731` and is not replayed.

## Acceptance checks
1. Existing stored task sets remain unchanged after migration.
2. A newly generated daily set contains exactly three distinct keys selected
   from the eligible 18-task pool.
3. All users receive the same set for the same WAT date.
4. Existing profile image, push subscription, verified TOTP, locality, gender,
   and date-of-birth conditions auto-complete when selected.
5. About, Explore and Complete Guide visits count only on the current WAT day.
6. A video guide counts only after at least 80% actual forward playback progress.
7. A valid poll ballot completes `vote_in_poll` when that task is selected.
8. The original 1/2/3 point award order and six-point cap remain intact.
9. Daily task icons render with transparent backgrounds and no labels.
10. Dark mode, narrow mobile layouts and reduced-motion settings remain usable.
11. Existing FixIt screens outside the new rewards section retain their styling.
