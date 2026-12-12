# Termux: prepare and push the FixIt release

This package is based on the live-source ZIP supplied for this task. Do not overwrite your only working copy. Start from your existing clone of `https://github.com/onwearinze/fixit`.

1. Download and extract this release ZIP to a temporary folder.
2. In Termux, enter your existing FixIt Git repository directory.
3. Run the commands below, changing `ZIP` to the actual path where you downloaded the release archive.

```bash
pkg update -y && pkg install -y git unzip rsync nodejs-lts
cd ~/fixit
ZIP="$HOME/storage/downloads/FixIt-9ja-live-source-updated-2026-12-12.zip"
TMP="$HOME/fixit-release-stage"
rm -rf "$TMP"
mkdir -p "$TMP"
unzip -q "$ZIP" -d "$TMP"
SRC="$TMP/fixit-main"
test -f "$SRC/package.json" || { echo 'Source folder not found in ZIP'; exit 1; }

git status --short
# Preserve .git, local .env files and any local uncommitted work.
rsync -a --delete --exclude='.git' --exclude='node_modules' --exclude='dist' --exclude='.env' --exclude='.env.*' "$SRC/" ./

npm ci
npm run typecheck
npm run build

# Create a review branch; this does not push to main.
git switch -c fixit-release-2026-12-12
git add -A
git commit -m "Add welcome and event push, admin AAL2 guard, referral qualification fix"
git push -u origin fixit-release-2026-12-12
```

Only continue to merge/deploy after the typecheck and build both pass and the migration/function deployment checklist has been completed. The commands intentionally do not push directly to `main`.

## Supabase deployment checklist

- Confirm migrations `20261212110157`, `20261212112221`, and `20261212130000` are applied exactly once.
- Deploy Edge Functions `welcome-push` and `push-campaign` from their folders.
- Confirm VAPID secrets are present in Supabase.
- Test with a non-admin account: enable push, receive welcome notification, and confirm MFA can remain disabled.
- Test with an admin account: login must block on authenticator setup/verification; an AAL1 admin database write must fail; an AAL2 admin write must succeed.
- Test a manual locality approval for a referred user: referrer receives exactly 3 qualified points and referral status becomes qualified.
- Test publishing a poll and verifying a report: eligible subscribed users in the matching geographic area receive a push.
- Test a push-only announcement at national and local scopes.

## Daily visit and poll reward migration
Before building/pushing, apply the new migration `supabase/migrations/20261212140000_fixit_daily_visit_qualifying_rewards.sql` to the linked Supabase project using your established Supabase migration workflow. It adds the daily-visit claim RPC, includes daily visits in qualifying points, and explicitly installs the two-point poll-vote reward. Do not manually award points from the browser; the database enforces one daily award per Africa/Lagos calendar day and one poll award per ballot.
