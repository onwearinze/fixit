# FixIt 9ja frontend verification

## Automated checks

Run from the repository root:

```sh
npm ci
npm run typecheck
npm run build
```

## Authenticated manual checks (production-safe)

Use dedicated test accounts; do not cast a real public poll ballot as a test.

1. Sign up with a test account; verify profile creation and optional gender persistence.
2. Sign in on the same browser installation; verify session restoration and idempotent installation claim.
3. Sign in to a second account on the same browser installation; verify the installation guard rejects it and signs out cleanly. Clear browser storage only on a disposable test browser if testing the documented limitation.
4. Open the Voting tab as an ordinary user. Verify only published polls and their choices appear; drafts remain hidden.
5. Confirm an unverified account cannot vote. Confirm a verified account outside the poll scope cannot vote.
6. On a dedicated test poll, verify the poll is unavailable before `starts_at`, accepts one vote while open, rejects a second vote, and rejects votes after `ends_at`.
7. Confirm individual ballot rows are not readable through the browser Data API. Confirm the user can only query their own `has_voted_in_poll` boolean.
8. Confirm aggregate results are unavailable to non-admin users until the poll closes and that demographic/geographic groups below five are suppressed.
9. As an administrator, create a draft with at least two choices, verify it appears in the admin view only, publish it, and confirm it becomes visible to eligible users. Cancel a separate test poll and verify it cannot accept votes.
10. Verify report creation, report sharing, account deletion, avatar upload/removal, About-page editing, privacy/cookie policy views, and the locality verification flows using dedicated test data.

## Known limitations

- Browser-installation claims are a privacy-preserving deterrent, not hardware attestation. Clearing browser storage or using another browser can create a new installation ID.
- A full authenticated end-to-end production test requires dedicated test credentials and must not use real users' accounts or live election ballots.
