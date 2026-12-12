# Rewards and administrator security — acceptance test plan

Run only in an isolated Supabase development project seeded with test users and reports.

## Qualifying-points matrix

| Report outcome | Contributor activity | Expected qualifying result |
|---|---|---|
| Under review | Reporter, supporters, challengers | 0 for all |
| Verified | Reporter receives support; users support/challenge | All net report-linked points qualify for each original contributor |
| Rejected | Reporter and supporters | 0 qualifying points |
| Rejected | Current challenger | 3 qualifying points (challenge point + upheld bonus) |
| Rejected | Former challenger who switched to support | 0 challenge qualification |
| Verified after rejection | Supporter with +3 and -3 reversal | 0 net support points |
| Verified after rejection | Original challenger with +1 and +2 bonus | 3 qualifying points |
| Status changes repeatedly | Any contributor | No duplicate award; current outcome drives qualification |

Also verify badges update when a report status changes and when ledger entries are inserted.

## Internal points transfers

- Disabled transfer flag rejects every request.
- Emergency stop rejects every request.
- Public-ID feature disabled rejects every request.
- Unverified sender is rejected.
- Unknown ID and self-transfer are rejected.
- Under-review points cannot be transferred.
- Rejected-report support points cannot be transferred.
- Rejected-report challenger points can be transferred only while the source user's current vote remains `challenge`.
- Reversal entries offset the original award before transfer eligibility is calculated.
- Insufficient balance is rejected.
- Same request UUID submitted repeatedly creates exactly one transfer.
- Concurrent transfers cannot overspend either account.
- Transferred points preserve source report and original contributor through multiple transfers.
- Sender and recipient see matching transfer references and counterparty public IDs.
- Account deletion/anonymisation does not leak private identifiers in transfer history.

## User PIN

- Unverified email cannot set a PIN.
- Authentication older than 10 minutes cannot set/reset a PIN.
- Valid matching four-digit PIN is stored only as a bcrypt hash.
- Mismatched PIN and non-four-digit input are rejected.
- Correct PIN verifies and resets failed-attempt count.
- Five incorrect attempts trigger a 15-minute lockout.
- A PIN reset requires recent authentication.
- No PIN value appears in logs, audit rows or database-readable fields.
- Confirm no withdrawal operation is enabled by this release.

## Administrator MFA and feature switches

- Admin without verified TOTP cannot access the admin workspace.
- Admin with enrolled TOTP must complete a challenge to obtain AAL2.
- AAL1 is denied by admin feature-switch RPC and admin RLS branches.
- AAL2 admin can use authorised admin controls.
- Verifier/moderator permissions remain limited to their existing scope.
- Admin session dropping to AAL1 is denied by the backend.
- Feature changes record actor, switch key, old value, new value and timestamp.
- Not-ready feature cannot be enabled.
- Solana-related controls cannot be enabled in this release.
- Emergency stop blocks transfers even when the transfer switch is ON.
- Test the break-glass MFA recovery procedure separately; do not permit self-service disabling of mandatory admin MFA.

## Release checks

- `npm ci`
- `npm run typecheck`
- `npm run build`
- SQL migration application and catalog review in isolated development Supabase
- RLS, grants, function execution permissions and storage policy review
- `git diff --check`
