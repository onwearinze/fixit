# FixIt Admin Operations Release

This release extends the community-accountability frontend with the remaining administrative workflow items:

- Search reports by title, description, community, LGA and state.
- Filter reports by state, LGA, status and created-date range.
- Admin-only bulk status updates with confirmation and per-report update calls (existing database status triggers continue to run for each report).
- Admin-only security-alert review and resolution.
- Conservative supporting-document retention cleanup: only rejected government-representative applications reviewed more than 90 days ago are eligible; the application record is retained. An administrator must explicitly confirm deletion.

## Important operational notes

- Points do not affect report priority, verification or government referral priority.
- Report authors' names remain hidden in public report views; public reputation badges show only the badge.
- Bulk updates are performed sequentially to preserve per-report triggers and make failures attributable. The UI reports the number of failed updates.
- Supporting-document cleanup is irreversible. It is deliberately limited to rejected applications older than 90 days and requires a second confirmation.
- Security alert display expects the `admin_security_alerts` table and its `id`, `alert_type` (or `event_type`), `details` (or `description`), `created_at` and `resolved_at` fields as created by the deployed accountability migration.
- The cleanup UI uses the existing `govrep-applications` storage bucket and `govrep_applications.supporting_document_paths` column. Storage/database permissions must permit an admin to remove these objects and update that column; errors are surfaced rather than silently ignored.

## Build and deploy

```bash
npm ci
npm run build
```

Review `git status` and the generated build before committing to `main`.
