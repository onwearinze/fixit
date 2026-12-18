# FixIt 9ja social-preview Worker

This Worker serves crawler-readable Open Graph/Twitter metadata for individual civic polls and community reports while keeping the PWA on GitHub Pages.

## Routes

- `/?poll=<share_token>` — published poll preview and redirect to `https://fixit9ja.org/?poll=<token>#voting`.
- `/?report=<share_token>` — report preview and redirect to `https://fixit9ja.org/?report=<token>#explore`.
- `/image?kind=poll&token=<share_token>` — generated 1200×630 PNG poll card.
- `/image?kind=report&token=<share_token>` — generated 1200×630 PNG fallback report card.
- `/health` — health check.

Report cards use the first image evidence file when available; image-less reports use the generated branded card. Polls always use a generated poll-specific card.

## Deploy prerequisites

1. Create a Cloudflare account and enable the `workers.dev` subdomain. A custom domain is optional.
2. Install dependencies in this directory with `npm install`.
3. Set Worker secrets:
   - `SUPABASE_URL` — the existing Supabase project URL.
   - `SUPABASE_SERVICE_ROLE_KEY` — the Supabase service-role key. This is a Worker secret only; never add it to the PWA or GitHub repository.
4. Optionally set `FIXIT_SITE_URL=https://fixit9ja.org`.
5. Run `npm run typecheck`, then `npm run deploy`. Cloudflare will provide a `https://<worker>.<account>.workers.dev` URL.
6. Confirm `<worker-url>/health` returns `ok`.
7. In GitHub repository Settings → Secrets and variables → Actions → Variables, add `VITE_SOCIAL_PREVIEW_BASE_URL` with the exact Worker URL.
8. Push the PWA changes. The GitHub Pages workflow injects this public base URL at build time.
9. Later, optionally attach `share.fixit9ja.org` as a Worker Custom Domain and change the GitHub variable to `https://share.fixit9ja.org`.

Until the Worker is deployed and the GitHub variable is configured, the frontend deliberately retains the current direct FixIt links. This prevents publishing broken share links.

## Security

The Worker uses the service-role key only for read-only public metadata lookups. It never returns user emails, reporter identities, descriptions, ballots, or private account data. Only published polls are shareable. Rejected, duplicate and archived reports are not exposed. Keep the service-role key in Worker secrets only.
