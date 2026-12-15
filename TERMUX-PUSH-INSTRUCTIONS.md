# Termux: validate and push the 15 December FixIt 9ja implementation

The supplied archive is based on the current GitHub `main` source snapshot checked during preparation (latest main commit: `8003dd1e1dff93a9f92bca3188e176ad44f006ec`). Keep your existing `.git`, `.env` files and local work. Do not overwrite a dirty checkout.

1. Put `FixIt-9ja-implementation-2026-12-15.zip` in Android Downloads.
2. Open Termux and run:

```bash
pkg update -y && pkg install -y git unzip rsync nodejs-lts
cd ~/fixit

# Stop if your checkout has uncommitted work.
git status --short
# If anything is listed, stop and preserve/commit/stash it before continuing.

git switch main
git pull --ff-only origin main

ZIP="$HOME/storage/downloads/FixIt-9ja-implementation-2026-12-15.zip"
TMP="$HOME/fixit-implementation-stage"
rm -rf "$TMP"
mkdir -p "$TMP"
unzip -q "$ZIP" -d "$TMP"
SRC="$TMP/fixit-main"
test -f "$SRC/package.json" || { echo 'Source folder not found in ZIP'; exit 1; }

# Review what will change before copying.
diff -qr . "$SRC" --exclude=.git --exclude=node_modules --exclude=dist --exclude=.env --exclude='.env.*' | head -200

# Preserve Git metadata, local environment files and installed dependencies.
rsync -a --delete --exclude='.git' --exclude='node_modules' --exclude='dist' --exclude='.env' --exclude='.env.*' "$SRC/" ./

npm ci
npm run typecheck
npm run build

git status --short
git add -A
git commit -m "Implement FixIt participation, rewards, push and video updates"
git push origin main
```

Do not continue to `git add`/commit/push if either `npm run typecheck` or `npm run build` fails. If `git pull` reports a conflict or non-fast-forward state, stop and share the output rather than forcing a reset.

## Supabase deployment after the GitHub push

After confirming the new commit is on `main`, the matching production deployment can proceed in this order:

1. Apply only `supabase/migrations/20261215120000_fixit_participation_rewards_video_and_push_updates.sql` once. Do not replay older migrations.
2. Deploy `supabase/functions/push-campaign` to update the admin verification-status audience filter.
3. Deploy `supabase/functions/process-push-events` with JWT verification disabled at the platform setting; the function itself checks `Authorization: Bearer $FIXIT_ENGAGEMENT_CRON_SECRET`.
4. Confirm the existing Edge Function secrets `FIXIT_ENGAGEMENT_CRON_SECRET`, `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` and optional `VAPID_SUBJECT` are present. The migration uses the existing vault secrets `project_url` and `fixit_engagement_cron_token` for the one-minute worker schedule.
5. Verify the cron job `fixit-push-event-worker` is active and test locality approval/rejection, successful sent/received transfers, a failed transfer attempt, a new referral and a newly qualified referral.
6. Test the video manager with a Vimeo player embed URL that is allowed to embed on `fixit9ja.org`, then confirm public visitors can play it without signing in to Vimeo.

The two recovered migration files `20261213025350` and `20261213140920` correspond to changes already applied in production. They are included for source-history completeness and must not be applied again.
