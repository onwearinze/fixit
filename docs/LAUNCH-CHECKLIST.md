# FixIt launch checklist

## Organisation and governance
- [ ] Confirm legal entity name, trustees, constitution and charitable objectives.
- [ ] Approve safeguarding, complaints, conflict-of-interest and financial-control policies.
- [ ] Open an organisational bank account; prohibit personal-account donations.
- [ ] Appoint accountable data-protection and platform administrators.

## Product and data
- [ ] Replace demo data and verify all live database queries.
- [ ] Implement a secure locality verification workflow and evidence review.
- [ ] Support reports affecting multiple communities and define eligible voter sets.
- [ ] Implement challenge reasons, evidence submission, appeals and moderator decisions.
- [ ] Add duplicate detection and report merge workflow.
- [ ] Add signed evidence URLs and moderation for uploaded media.
- [ ] Add public referral and intervention status pages.
- [ ] Add audited priority calculation and equity safeguards for low-connectivity communities.
- [ ] Add secure admin role assignment and MFA for staff.
- [ ] Complete accessibility, low-end Android, low-bandwidth and offline tests.

## Security and privacy
- [ ] Review all Supabase RLS policies with a security reviewer.
- [ ] Tighten profile update policy so users cannot change role or locality_verified.
- [ ] Add server-side admin functions for verification, role changes and status transitions.
- [ ] Review storage access and private media handling.
- [ ] Complete privacy notice, consent, retention and deletion procedures under NDPA.
- [ ] Perform dependency, penetration and abuse testing.
- [ ] Set backups, incident response and recovery procedures.

## Donations and interventions
- [ ] Do not enable donations until the Foundation's account and controls are ready.
- [ ] Select an appropriately licensed payment provider and validate webhooks server-side.
- [ ] Reconcile every payment reference and prevent duplicate confirmations.
- [ ] Publish restricted-donation, refund and surplus-fund policies.
- [ ] Establish procurement, quotations, delivery inspection and project sign-off.

## National readiness
- [ ] Validate state/LGA/community directory and boundary data.
- [ ] Recruit and train moderators and verification partners.
- [ ] Establish escalation routes for urgent safety and public-health reports.
- [ ] Establish referral contacts and protocols with government agencies.
- [ ] Publish a transparent methodology for priority scores and interventions.
- [ ] Pilot in selected communities before scaling verification operations nationally.
