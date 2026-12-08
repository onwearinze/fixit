# FixIt 9ja — 4 December update deployment

This package is a frontend/source update for the existing production project. It includes the new application code, migration snapshots matching the 4 December production ledger entries created during this update, updated regression checks and the migration-baseline warning.

## Before pushing

1. Confirm the repository is on `main` and pull the latest changes.
2. Extract this package into the repository root, allowing it to replace the matching source and documentation files.
3. Run `npm ci`, `npm run typecheck` and `npm run build`.
4. Inspect `git status` and `git diff --check`. Do not add `.env`, service-role keys, local `node_modules` or build output.
5. Commit to `main` and push. GitHub Actions will deploy the frontend.

Example from Termux, after downloading `fixit-december-04-update.zip` into the repository directory:

```sh
cd ~/fixit
git checkout main
git pull origin main
unzip -o ~/Download/fixit-december-04-update.zip -d .
npm ci
npm run typecheck
npm run build
git diff --check
git status --short
git add src docs supabase/migrations supabase/MIGRATION-BASELINE.md
git commit -m "Build FixIt search, government responses and accountability updates"
git push origin main
```

Do not run `supabase db push` from this package. The live production database already has the migrations applied, but the local migration history is still incomplete because the exact SQL for several earlier 4 December production migrations is not present in the uploaded source. See `supabase/MIGRATION-BASELINE.md`.

## Supabase dashboard settings still requiring owner action

The frontend now sends explicit confirmation and password-recovery redirects to `https://fixit9ja.org`. In Supabase Authentication → URL Configuration, set the Site URL to `https://fixit9ja.org` and add `https://fixit9ja.org/**` to Redirect URLs. Email delivery still depends on the project's configured SMTP/provider and sender-domain authentication; this package cannot change those dashboard settings.
