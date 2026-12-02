# Deployment guide — FixIt PWA

## Cost target
The project uses free-tier hosting and backend services. There is no paid developer tooling or paid API requirement in the source. Free-tier quotas, account requirements, provider policies and availability can change. Production usage may require paid infrastructure; zero-cost development is not a guarantee of unlimited zero-cost operations.

## GitHub repository
Create a public repository named `fixit` under the FixIt Foundation's GitHub organisation/account. Upload the contents of this project to the repository root (not the containing folder). Commit to `main`.

If using Git locally:

```bash
git init
git add .
git commit -m "Initial FixIt PWA"
git branch -M main
git remote add origin https://github.com/ORG-OR-USERNAME/fixit.git
git push -u origin main
```

## Supabase
Create a free Supabase project. Run the migration `supabase/migrations/0001_initial.sql` once in the SQL Editor. Set the Auth site URL and redirect allowlist to the GitHub Pages URL. Configure email confirmation and test sign-up/login. Copy the project URL and anon key into GitHub Actions repository secrets named `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`.

Never use the Supabase `service_role` key in the frontend or in build-time secrets. The browser only receives the anon key; access is constrained by RLS and RPC checks.

## GitHub Pages
In repository Settings → Pages, choose GitHub Actions. The workflow `.github/workflows/deploy.yml` installs dependencies, builds the PWA and deploys `dist/`. The expected URL is `https://ORG-OR-USERNAME.github.io/fixit/`.

## First admin
After registering the initial trusted FixIt administrator account, run the admin promotion SQL in `README.md` in Supabase SQL Editor. This should be performed by the project owner only.

## Before public promotion
Complete every applicable item in `LAUNCH-CHECKLIST.md`. At minimum, verify that the SQL migration runs cleanly in a fresh Supabase project, test RLS using anonymous, ordinary, verifier and admin accounts, test locality vote rejection across communities, and test the GitHub Pages PWA on low-end Android devices.
