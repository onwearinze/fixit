# Termux — prepare and push the 17 December FixIt update

The update ZIP overlays the existing GitHub `main` checkout. It is not a standalone
replacement repository. Keep `.git` and your existing local `.env` files.

## 1. Check the working tree

```bash
cd ~/FixIt-CompleteGuide-Work
git status --short
```

If any files are listed, stop and preserve/commit/stash those changes before overlaying
the package. Do not overwrite uncommitted work.

## 2. Extract and overlay the update ZIP

Change the ZIP filename below to the exact downloaded filename.

```bash
termux-setup-storage
pkg install -y unzip rsync git
ZIP="$HOME/storage/downloads/FixIt-Updated-Source-2026-12-17.zip"
TMP="$HOME/fixit-17-dec-update"
rm -rf "$TMP"
mkdir -p "$TMP"
unzip -q "$ZIP" -d "$TMP"
rsync -av "$TMP/" "$HOME/FixIt-CompleteGuide-Work/" \
  --exclude='.git/' --exclude='node_modules/' --exclude='dist/' \
  --exclude='.env' --exclude='.env.*'
cd "$HOME/FixIt-CompleteGuide-Work"

# The production migration ledger records this feature migration under
# 20261215225117, so remove the older source filename to avoid a duplicate.
rm -f supabase/migrations/20261215120000_fixit_participation_rewards_video_and_push_updates.sql
```

## 3. Validate before staging

```bash
npm ci
npm run typecheck
npm run build
git status --short
```

Do not stage or push if any command fails. Share the complete error output so it can
be corrected first.

## 4. Supabase deployment gate

Before the new frontend is pushed/deployed, apply these new migrations once, in order,
and deploy the updated `announcement-broadcast` Edge Function:

- `supabase/migrations/20261217015500_fixit_community_badge_names.sql`
- `supabase/migrations/20261217015600_fixit_admin_overview_aggregates.sql`
- `supabase/migrations/20261217015700_fixit_email_announcement_cycles.sql`
- `supabase/functions/announcement-broadcast/index.ts`

The 15 December participation/video/push migration is already recorded in production
as `20261215225117`; do not apply it again. The 16 December outside-locality scope
migration is already applied and must not be replayed.

## 5. Commit and push only after validation and backend deployment

```bash
git add -A
git commit -m "Build FixIt complete guide and admin improvements"
git push origin main
```

Then monitor the GitHub Actions deployment and verify the live site. This package
preparation did not push to GitHub or deploy Supabase changes.
