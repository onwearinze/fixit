# FixIt production migration baseline — 4 December 2026

## Production project

- Supabase project: `fixit` (`ebfjtsswpxlgciozllsg`)
- Production database: PostgreSQL 17.12, eu-north-1
- Frontend repository: `onwearinze/fixit`, branch `main`

## Live migration ledger

The production ledger was checked directly on 4 December 2026. It contains the following entries:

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
| 20261204043253 | use_invoker_for_public_search_and_geography |

## Migration-source reconciliation warning

The uploaded package and GitHub `main` originally contained only the three 3 December migrations. The live database has additional applied migration versions from 4 December (40907 through 41926) whose original SQL files are not present in the uploaded package or current repository snapshot. Their live schema and function behaviour were inspected directly; the missing historical SQL has not been reconstructed or fabricated here.

The migration files included here cover the 4 December changes made during this work, matching their production version IDs. The earlier live migrations (40907–41926) remain an incomplete local history until their exact SQL source is recovered.

**Do not run `supabase db push`, `supabase migration up`, `supabase db reset`, or automated schema deployment from this partial history.** First recover the missing SQL for the existing live migrations and reconcile the complete history. The GitHub Actions workflow deploys the frontend only and does not run database migrations.

## Important live schema decisions

- `govrep_applications`, `govrep_claims`, `govrep_claim_votes`, `need_milestones` and `need_milestone_updates` already existed in production. Frontend code uses those live structures and RPCs; it does not create duplicate government workflow tables.
- Report milestones use the existing `need_milestones` and `need_milestone_updates` tables, including their admin-only writes and audit history.
- The new `report_milestones` table created during initial reconciliation was empty and was dropped. The redundant storage policies created for unused buckets were removed. Empty bucket records may remain; application code uses the existing `govrep-applications`, `govrep-claim-evidence` and `report-milestone-evidence` buckets.
- `get_poll_results` enforces participant-only access and the 20-ballot threshold. Individual ballots remain private.
- Search and official geography selector RPCs use `SECURITY INVOKER` and the existing public-read RLS policies.
