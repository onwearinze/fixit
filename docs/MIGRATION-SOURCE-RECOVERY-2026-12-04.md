# FixIt migration source recovery — 4 December 2026

This recovery package restores 11 December 4 migration SQL source files from the earlier archived release package `fixit-2026-12-04-release.zip`. The SQL bytes are preserved. No SQL has been executed against Supabase by this recovery process.

## Recovered migration sources
- `20261204040907_add_govrep_role.sql` — SHA-256 `56691fd1885a81c7051c2f8ba2742d05aec2a77216d49fb499671e6c5ee49317`
- `20261204040937_government_claims_milestones_locality_and_voter_results.sql` — SHA-256 `a24306c9b92163adfe5c49acb2b22e6d3c1bd4cc18da51613b9d7c744a4c1f1b`
- `20261204041011_govrep_application_and_report_geography_validation.sql` — SHA-256 `70dbe3a822466ae9d02d5adc954cf28eefe55094acbe0b3e43da9c29b7a8e487`
- `20261204041258_validate_profile_geography_and_audit_milestones.sql` — SHA-256 `fca6d4a399af7c8d1a91cb462da31c3a74df417a268ffb6cbab3aaca797df258`
- `20261204041349_report_milestone_progress_update_history.sql` — SHA-256 `c1c8322239bc47c51bf7a9c5d03d65609fc1acc4512d3c508985e71949045319`
- `20261204041427_publish_report_evidence_images.sql` — SHA-256 `b0dd37575a08f0716f6699cc1843083510332a01ab65296cf5007f7af7fe4ff4`
- `20261204041621_preserve_existing_profile_locality_values.sql` — SHA-256 `87c957b8c810244baffc1daad3342becb7b3785a95ec383e8e755e26213b2ed5`
- `20261204041643_tighten_govrep_application_and_claim_state_authority.sql` — SHA-256 `4d2c2e58ffed720115cfd41d103f0e561ccc5d686396e1747c459ad9b95af704`
- `20261204041823_restrict_milestone_audit_trigger_function.sql` — SHA-256 `6afbeccfbcf545f578d6e06ab7311cb252459900a14d80331b1d691637a4e085`
- `20261204041852_replace_security_definer_metrics_view.sql` — SHA-256 `235373a0e84279b59d7582167e9415506fb7fe641f0216a5d98020f1b5a81046`
- `20261204041926_normalize_profile_locality_comparisons.sql` — SHA-256 `0e3a2c0d5a6eba7cd0b5150223cda6689a72a787fbfaf6ee9bf0d9d0c557e046`

## Version discrepancy: 20261204041926

The earlier release archive contains `20261204041922_normalize_profile_locality_comparisons.sql`, while the live Supabase migration ledger records version `20261204041926` with the same migration name. The SQL content is preserved unchanged and placed at the ledger-matching filename `20261204041926_normalize_profile_locality_comparisons.sql`. Its deployed `validate_profile_geography()` and `update_my_profile(text,text,text,text)` definitions were compared with the recovered SQL and match in substantive logic and behaviour. The original archive filename/version discrepancy remains documented; this is a source recovery mapping, not proof of byte-for-byte identity with the SQL originally submitted to Supabase.

## Still unrecovered

Three live 3 December migration entries still have no exact SQL source in the available repository snapshots or release archives:
- `20261203031134_fixit_frontend_profile_avatar_and_site_content_permissions`
- `20261203165445_account_deletion_anonymize_profile_references`
- `20261203165531_include_share_token_in_needs_metrics_view`

Older archived migrations in `docs/migration-archive/` may describe overlapping functionality, but they are not substituted for these exact production migration sources.

## Safety

All 11 recovered files belong in `supabase/migrations/` for source-history reconstruction only. Do not run `supabase db push`, `supabase migration up`, `supabase db reset`, or any migration replay. The live database already records these migrations as applied. First recover the three remaining 3 December SQL sources and complete a full migration-ledger audit.
