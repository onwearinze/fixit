FixIt 9ja — Google OAuth and refresh-position update

The Supabase migration is ALREADY applied to the live project. This package copies its SQL source into the repository for version control; do not replay it.

In Termux, from ~/fixit:
  unzip -o ~/storage/downloads/fixit-google-auth-refresh.zip -d .
  node fixit-google-auth-refresh/apply-google-auth-refresh.mjs
  npm ci
  npm run typecheck
  npm run build
  git diff --check
  git status --short

If all checks pass:
  git add src/App.tsx src/styles.css supabase/migrations/20261204160021_google_oauth_profile_name_fallback.sql
  git commit -m "Add Google sign-in and persistent page navigation"
  git push origin main

Google OAuth returns users to the FixIt page they started from. New Google accounts are prompted to complete their display name and locality before proceeding. Supabase automatically links verified identities that share the same email address.

The current main section is stored in the URL fragment, so refreshing restores the same section. Google Client Secrets must remain in Supabase and must never be added to frontend code or GitHub.
