# FixIt production migration baseline — 6 December 2026

## Production project

- Supabase project: `fixit` (`ebfjtsswpxlgciozllsg`)
- Production database: PostgreSQL 17.12, eu-north-1
- Frontend repository: `onwearinze/fixit`, branch `main`

## Live migration ledger

The production ledger was checked directly on 6 December 2026. It contains 37 entries:

| Version | Recorded migration |
|---|---|
| 20261203031134 | fixit_frontend_profile_avatar_and_site_content_permissions |
| 20261203165445 | account_deletion_anonymize_profile_references |
| 20261203165531 | include_share_token_in_needs_metrics_view |
| 20261203184545 | profile_gender_private_demographics |
| 20261203184607 | democratic_voting_polls_and_private_ballots |
| 20261203184613 | privacy_preserving_device_installation_guard |
| 20261204040907 | add_govrep_role |
| 20261204040937 | government_claims_milestones_locality_and_voter_results |
| 20261204041011 | govrep_application_and_report_geography_validation |
| 20261204041258 | validate_profile_geography_and_audit_milestones |
| 20261204041349 | report_milestone_progress_update_history |
| 20261204041427 | publish_report_evidence_images |
| 20261204041621 | preserve_existing_profile_locality_values |
| 20261204041643 | tighten_govrep_application_and_claim_state_authority |
| 20261204041823 | restrict_milestone_audit_trigger_function |
| 20261204041852 | replace_security_definer_metrics_view |
| 20261204041926 | normalize_profile_locality_comparisons |
| 20261204042340 | add_govrep_role |
| 20261204042512 | search_milestones_lga_scope_and_geo_selectors |
| 20261204042753 | search_metrics_and_public_govrep_evidence |
| 20261204042807 | secure_govrep_application_document_storage |
| 20261204043115 | use_existing_need_milestone_tables |
| 20261204043206 | remove_unused_government_storage_policies |
| 20261204043253 | use_invoker_for_public_search_and_geography |
| 20261204054445 | fix_locality_verification_state_only_auto_approval |
| 20261204062313 | lga_fallback_verification_and_admin_deletion_controls |
| 20261204062522 | lga_fallback_point_match_with_boundary_margin |
| 20261204064130 | allow_lga_and_community_gps_verification_results |
| 20261204160021 | google_oauth_profile_name_fallback |
| 20261204204348 | allow_oauth_signup_without_locality |
| 20261204222437 | community_accountability_points_notifications_admin |
| 20261205004836 | fixit_public_badge_privacy_and_rls_hardening |
| 20261206020045 | add_fixit_volunteer_role |
| 20261206020106 | fixit_volunteer_programme_and_live_ballot_features |
| 20261206020249 | fixit_volunteer_resignation_and_locality_guard |
| 20261206020309 | fixit_private_profile_photo_storage |
| 20261206020558 | fixit_private_user_profile_visibility |

## Migration-source recovery status

Eleven December 4 migration SQL sources have been recovered from the earlier archived release package `fixit-2026-12-04-release.zip` and restored by the accompanying recovery package. Their SQL bytes are preserved. No SQL was executed against Supabase during recovery.

The archive named the locality-normalisation source `20261204041922_normalize_profile_locality_comparisons.sql`, while the live ledger records version `20261204041926` with the same migration name. The SQL bytes are unchanged and the recovered file is named to match the authoritative live ledger version (`20261204041926_normalize_profile_locality_comparisons.sql`). The deployed `validate_profile_geography()` and `update_my_profile(text,text,text,text)` definitions were compared with the recovered SQL and match in substantive logic and behaviour. The original filename/version discrepancy is documented in `docs/MIGRATION-SOURCE-RECOVERY-2026-12-04.md`; this is not proof of byte-for-byte identity with the SQL originally submitted to Supabase.

Three live 3 December migration entries remain without their exact SQL source in the available repository snapshots and release archives:

- `20261203031134_fixit_frontend_profile_avatar_and_site_content_permissions`
- `20261203165445_account_deletion_anonymize_profile_references`
- `20261203165531_include_share_token_in_needs_metrics_view`

Older archived migrations in `docs/migration-archive/` may describe overlapping functionality, but they are not substitutes for these exact production migration sources. The migration history therefore remains incomplete until those three exact SQL sources are recovered and the full ledger is audited.

**Do not run `supabase db push`, `supabase migration up`, `supabase db reset`, or automated database migration deployment.** The live database already records the recovered migrations as applied. Recover the three remaining 3 December SQL sources and complete the full history audit before considering any migration tooling.

## Important live schema decisions

- `govrep_applications`, `govrep_claims`, `govrep_claim_votes`, `need_milestones` and `need_milestone_updates` already existed in production. Frontend code uses those live structures and RPCs; it does not create duplicate government workflow tables.
- Report milestones use the existing `need_milestones` and `need_milestone_updates` tables, including their admin-only writes and audit history.
- The new `report_milestones` table created during initial reconciliation was empty and was dropped. The redundant storage policies created for unused buckets were removed. Empty bucket records may remain; application code uses the existing `govrep-applications`, `govrep-claim-evidence` and `report-milestone-evidence` buckets.
- `get_poll_results` enforces participant-only access and the 20-ballot threshold. Individual ballots remain private.
- Search and official geography selector RPCs use `SECURITY INVOKER` and the existing public-read RLS policies.


## LGA verification and admin deletion

- Profiles now distinguish `community`, `lga`, and `none` verification levels. LGA-verified users may vote in national, state and matching-LGA polls, but not community polls.
- Community auto-verification requires a fresh GPS fix with accuracy <=100m and an exact declared ward match. LGA fallback accepts fresh GPS accuracy <=2,500m when the point lies inside the declared LGA and is at least 100m or 10% of reported accuracy from the LGA boundary, whichever is greater.
- Changing the declared state, LGA or community resets locality verification. Staff approvals grant community-level verification.
- The 4 December 06:23 migration source is a reconstructed snapshot of the deployed changes, not independently proven byte-for-byte identical to the original SQL submitted to Supabase. Do not replay it.
- Admin-only report and poll deletion RPCs write audit entries. Reports linked to interventions/referrals cannot be deleted. Poll deletion removes ballots and candidates first.

## Additional migration-source recovery — 5 December 2026

The seven missing source records have now been exported/reconstructed from the live ledger. The final missing source is `20261204222437_community_accountability_points_notifications_admin.sql`. Its 18,772-byte SQL text matches the production ledger's `statements` array joined with two newlines (MD5 `b204dc2d9b8bab2a5b5ef1db727d727b`). This verifies the ledger-exported SQL text, not the original submitted local file bytes. See `docs/MIGRATION-SOURCE-RECOVERY-2026-12-05.md` for the recovery distinction and the six other ledger-derived files.

These files are repository-history recovery only. All corresponding versions are already applied in production. Do not replay them against the live database.


## Production migrations applied — 6 December 2026

The following migrations were applied directly to the existing production project after the 5 December public-badge/RLS hardening migration. Their SQL sources are included in this release archive for repository history. **They are already applied; do not replay them.**

| Version | Migration |
|---|---|
| 20261206020045 | add_fixit_volunteer_role |
| 20261206020106 | fixit_volunteer_programme_and_live_ballot_features |
| 20261206020249 | fixit_volunteer_resignation_and_locality_guard |
| 20261206020309 | fixit_private_profile_photo_storage |
| 20261206020558 | fixit_private_user_profile_visibility |

These changes add the `volunteer` role, the five-active-volunteer-per-LGA application workflow, one-time rejection, volunteer resignation/revocation, party-logo candidate metadata, per-user randomized pre-vote ballot ordering, post-vote vote-ranked ordering, participant-only aggregate results after the 20-ballot threshold, and private profile-photo storage.

The profile-photo bucket is now private. `profiles.avatar_url` stores an owner-scoped storage path rather than a public URL. The frontend must create short-lived signed URLs for the signed-in user's own profile photo. The `profiles` SELECT policy now permits only the profile owner and administrators to read profile rows.

Existing profile-photo objects remain in the bucket; their paths were migrated in `profiles.avatar_url`. No photo objects were deleted.


## 6 December 2026 — admin-managed donations

- `20261206043000_fixit_admin_managed_donations.sql` — creates RLS-protected admin-managed public donation methods. Apply this migration to production before deploying the matching frontend.
