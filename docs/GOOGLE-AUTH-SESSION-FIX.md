# FixIt 9ja — Google authentication session fix

This update changes the frontend authentication lifecycle in `src/App.tsx`.

- Supabase authentication events are handled synchronously only for lightweight UI state changes.
- Device-installation verification and profile queries are deferred until after the Supabase auth callback returns. This avoids re-entering Supabase while its auth lock is held.
- Duplicate `INITIAL_SESSION`, `SIGNED_IN`, and token-refresh notifications for the same user are deduplicated while a session is being processed.
- A session generation guard prevents a delayed verification/profile request from restoring a profile after the user has signed out or another session has replaced it.
- The Google OAuth redirect uses the site root rather than carrying a client-side hash fragment into the OAuth callback. The current FixIt section is saved before redirect and restored by the existing tab-persistence logic.

The device-installation RPC and its database security rule are unchanged. Email/password registration, sign-in, password recovery, profile onboarding, and locality checks are unchanged.

## Validation

The edited TSX file passed TypeScript transpilation/syntax validation. A full `npm run typecheck` and `npm run build` could not be completed in the packaging environment because dependency installation (`npm ci`) did not complete. Run both commands in the existing Termux project after extracting this update and before pushing to `main`.
