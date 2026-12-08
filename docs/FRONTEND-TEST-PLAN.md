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


## Additional regression tests — 4 December 2026

11. As a visitor, search for a report from the Explore page and a published voting exercise from the Voting page. Confirm no unpublished poll appears in search.
12. Create a community report with a state, LGA and official ward. Create a separate LGA-wide report with no ward. Confirm state-only and mismatched state/LGA/ward combinations are rejected by the database.
13. Confirm the report's uploaded evidence photographs display on its public detail view.
14. Submit a government representative application as a locality-verified user. Confirm supporting documents are private, the applicant cannot approve themselves, and only an admin can approve/reject/revoke.
15. As an approved govrep, submit a government response to a report in the approved state. Confirm a report in another state is rejected and the original report cannot be edited by the govrep.
16. As locality-verified users, assess a government claim as True, False or No evidence. Confirm unverified users cannot vote, individual assessments are not publicly readable, and aggregate counts are displayed.
17. As an admin, create, edit, pause/block, complete and delete a report milestone; add progress updates and evidence. Confirm the public report shows the milestone history.
18. On a dedicated test poll, verify results remain hidden below 20 ballots and from participants who have not voted. After the twentieth ballot, verify a participant who voted sees aggregate results without reloading. Confirm individual ballot rows remain inaccessible.
19. Test signup confirmation links and resend confirmation; verify the confirmation redirect opens the sign-in screen at `https://fixit9ja.org`. Test password recovery from email through password update.
20. Adjust avatar crop/zoom/position, save, and verify the displayed avatar framing exactly matches the preview.
