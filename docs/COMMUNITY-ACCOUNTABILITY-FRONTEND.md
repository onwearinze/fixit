# Community accountability frontend update — 4 December 2026

This update connects the FixIt interface to the community-accountability database objects already deployed in the linked Supabase project.

## Included
- Private profile dashboard for total community points, current badge, recent points ledger entries, and notifications.
- Public report cards and report details show the reporter's reputation badge only. They do not show the reporter's name.
- Report details include status-change history.
- Report submission checks for similar reports in the same locality and warns the user without blocking a legitimate new report.
- Challenge flow no longer asks whether the challenger wants their identity displayed; the frontend always submits `p_challenger_public: false`.
- Admin workspace invokes `run_fixit_admin_maintenance` when an administrator opens it, allowing the existing stale-locality-request cleanup function to run.

## Backend dependency
The linked Supabase project already has the community points, badge, notifications, status-history, duplicate-report, maintenance, and audit objects deployed. The source ZIP supplied for this update did not contain the SQL migration file for that later deployment. This folder therefore does not attempt to recreate that already-applied database migration. Keep the live Supabase project in sync with the backend state described in the project change history.

## Build verification
The package dependencies could not be installed in the build environment because the npm registry request timed out and the required Vite/TypeScript packages were not available in the local cache. Run `npm ci` and `npm run build` after extracting this ZIP in Termux or another network-enabled Node.js environment before deployment.
