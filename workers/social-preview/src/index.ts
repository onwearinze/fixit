import { ImageResponse } from 'workers-og';

interface Env {
  SUPABASE_URL: string;
  SUPABASE_SERVICE_ROLE_KEY: string;
  FIXIT_SITE_URL?: string;
}

type ReportRow = {
  title: string;
  state: string;
  lga: string;
  community: string | null;
  locality_scope: 'community' | 'lga' | 'state' | null;
  evidence: string[] | null;
  status: string;
  share_token: string;
};

type PollRow = {
  title: string;
  geographic_scope: 'national' | 'state' | 'lga' | 'community';
  state: string | null;
  lga: string | null;
  community: string | null;
  status: string;
  share_token: string;
};

const DEFAULT_SITE = 'https://fixit9ja.org';
const BRAND_GREEN = '#064b36';
const BRAND_ORANGE = '#ff963b';

function esc(value: unknown): string {
  return String(value ?? '').replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]!));
}

function coverage(row: { geographic_scope?: string; locality_scope?: string | null; state?: string | null; lga?: string | null; community?: string | null }): string {
  const scope = row.geographic_scope || row.locality_scope || 'community';
  if (scope === 'national') return 'Nigeria-wide';
  if (scope === 'state') return row.state ? `${row.state} State` : 'State-wide';
  if (scope === 'lga') return [row.lga, row.state].filter(Boolean).join(', ') || 'LGA-wide';
  return [row.community, row.lga, row.state].filter(Boolean).join(', ') || 'Community-wide';
}

function storagePublicUrl(env: Env, path: string): string {
  const base = env.SUPABASE_URL.replace(/\/$/, '');
  const encoded = path.split('/').map(encodeURIComponent).join('/');
  return `${base}/storage/v1/object/public/need-evidence/${encoded}`;
}

async function getOne<T>(env: Env, table: string, token: string, select: string, extra = ''): Promise<T | null> {
  const url = new URL(`/rest/v1/${table}`, env.SUPABASE_URL);
  url.searchParams.set('select', select);
  url.searchParams.set('share_token', `eq.${token}`);
  url.searchParams.set('limit', '1');
  if (extra) for (const [key, value] of new URLSearchParams(extra)) url.searchParams.set(key, value);
  const response = await fetch(url, {
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
    },
  });
  if (!response.ok) throw new Error(`Supabase lookup failed (${response.status})`);
  const rows = await response.json() as T[];
  return rows[0] || null;
}

function cardMarkup(title: string, label: string, place: string, type: 'POLL' | 'COMMUNITY REPORT'): string {
  return `
  <div style="width:1200px;height:630px;display:flex;flex-direction:column;justify-content:space-between;background:${BRAND_GREEN};color:#fff;padding:58px 70px;font-family:Arial,sans-serif;position:relative;overflow:hidden">
    <div style="position:absolute;right:-100px;top:-170px;width:520px;height:520px;border-radius:260px;background:#0d6549;display:flex"></div>
    <div style="position:absolute;right:90px;bottom:-250px;width:560px;height:560px;border-radius:280px;border:26px solid #f2e9ad;display:flex"></div>
    <div style="display:flex;align-items:center;gap:18px;z-index:2">
      <div style="width:78px;height:78px;border:4px solid #f4e7a2;border-radius:18px;display:flex;align-items:center;justify-content:center;font-size:52px;font-weight:900;color:#fff">F<span style="color:${BRAND_ORANGE}">✓</span></div>
      <div style="display:flex;flex-direction:column"><span style="font-size:34px;font-weight:900;letter-spacing:1px">FIXIT 9JA</span><span style="font-size:18px;color:#f5c46b;font-weight:700">9JA IS HOME, LET’S FIXIT.</span></div>
      <div style="margin-left:auto;border:1px solid #7db39b;border-radius:30px;padding:12px 20px;font-size:18px;font-weight:700;color:#d8eee1">${type}</div>
    </div>
    <div style="display:flex;flex-direction:column;gap:20px;z-index:2;max-width:1040px">
      <div style="font-size:22px;letter-spacing:5px;color:#a9d2bd;font-weight:700">${label}</div>
      <div style="font-size:58px;line-height:1.12;font-weight:900;display:flex;max-height:260px;overflow:hidden">${esc(title)}</div>
      <div style="display:flex;align-items:center;gap:14px;font-size:25px;color:#f5e9b7;font-weight:700"><span style="color:${BRAND_ORANGE}">●</span> ${esc(place)}</div>
    </div>
    <div style="display:flex;justify-content:space-between;align-items:center;border-top:2px solid #4d806b;padding-top:20px;z-index:2;font-size:22px;color:#d7e9de"><span>See a need. Make it visible. Build stronger communities.</span><span style="font-weight:900">FIXIT9JA.ORG</span></div>
  </div>`;
}

function htmlPage(input: { title: string; description: string; image: string; imageType?: string; canonical: string; redirect: string }): Response {
  const title = esc(input.title);
  const description = esc(input.description);
  const image = esc(input.image);
  const canonical = esc(input.canonical);
  const imageType = esc(input.imageType || 'image/png');
  const redirect = JSON.stringify(input.redirect).replace(/</g, '\\u003c');
  return new Response(`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title><meta name="description" content="${description}"><meta name="robots" content="index,follow"><link rel="canonical" href="${canonical}"><meta property="og:type" content="website"><meta property="og:site_name" content="FixIt 9ja"><meta property="og:title" content="${title}"><meta property="og:description" content="${description}"><meta property="og:url" content="${canonical}"><meta property="og:image" content="${image}"><meta property="og:image:secure_url" content="${image}"><meta property="og:image:type" content="${imageType}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="${title}"><meta name="twitter:description" content="${description}"><meta name="twitter:image" content="${image}"><meta http-equiv="refresh" content="0;url=${canonical}"></head><body><p>Opening FixIt 9ja… <a href="${canonical}">Continue</a></p><script>location.replace(${redirect})</script></body></html>`, {
    headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=300, s-maxage=900', 'x-content-type-options': 'nosniff' },
  });
}

function notFound(): Response {
  return new Response('This FixIt share link is unavailable.', { status: 404, headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' } });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const site = (env.FIXIT_SITE_URL || DEFAULT_SITE).replace(/\/$/, '');

    if (url.pathname === '/health') return new Response('ok', { headers: { 'content-type': 'text/plain' } });

    if (url.pathname === '/image') {
      const kind = url.searchParams.get('kind');
      const token = url.searchParams.get('token') || '';
      if (!token || token.length > 100 || !['poll', 'report'].includes(kind || '')) return notFound();
      try {
        if (kind === 'poll') {
          const poll = await getOne<PollRow>(env, 'voting_polls', token, 'title,geographic_scope,state,lga,community,status,share_token', 'status=eq.published');
          if (!poll) return notFound();
          return new ImageResponse(cardMarkup(poll.title, 'CIVIC POLL', coverage(poll), 'POLL'), { width: 1200, height: 630 });
        }
        const report = await getOne<ReportRow>(env, 'needs', token, 'title,state,lga,community,locality_scope,evidence,status,share_token');
        if (!report || ['rejected', 'duplicate', 'archived'].includes(report.status)) return notFound();

        const firstEvidence = (report.evidence || []).find((path) => /\.(jpe?g|png|webp)$/i.test(path));
        if (firstEvidence) {
          const photo = await fetch(storagePublicUrl(env, firstEvidence), {
            cf: { cacheTtl: 3600, cacheEverything: true },
          });

          if (photo.ok && photo.body) {
            const contentType = photo.headers.get('content-type') ||
              (/\.png$/i.test(firstEvidence) ? 'image/png' : /\.webp$/i.test(firstEvidence) ? 'image/webp' : 'image/jpeg');

            return new Response(photo.body, {
              headers: {
                'content-type': contentType,
                'cache-control': 'public, max-age=3600, s-maxage=86400',
                'x-content-type-options': 'nosniff',
              },
            });
          }
        }

        return new ImageResponse(cardMarkup(report.title, 'A COMMUNITY NEED', coverage(report), 'COMMUNITY REPORT'), { width: 1200, height: 630 });
      } catch (error) {
        return new Response(error instanceof Error ? error.message : 'Image generation failed', { status: 502 });
      }
    }

    const pollToken = url.searchParams.get('poll');
    const reportToken = url.searchParams.get('report');
    const ref = url.searchParams.get('ref');
    if ((pollToken && reportToken) || (!pollToken && !reportToken)) return notFound();
    const token = pollToken || reportToken || '';
    if (token.length > 100) return notFound();

    try {
      if (pollToken) {
        const poll = await getOne<PollRow>(env, 'voting_polls', pollToken, 'title,geographic_scope,state,lga,community,status,share_token', 'status=eq.published');
        if (!poll) return notFound();
        const destination = new URL(`${site}/`);
        destination.searchParams.set('poll', pollToken);
        if (ref) destination.searchParams.set('ref', ref);
        destination.hash = 'voting';
        const image = `${url.origin}/image?kind=poll&token=${encodeURIComponent(pollToken)}&v=2`;
        return htmlPage({ title: `${poll.title} | FixIt 9ja`, description: `View this FixIt 9ja civic poll. Coverage: ${coverage(poll)}.`, image, canonical: destination.toString(), redirect: destination.toString() });
      }

      const report = await getOne<ReportRow>(env, 'needs', reportToken!, 'title,state,lga,community,locality_scope,evidence,status,share_token');
      if (!report || ['rejected', 'duplicate', 'archived'].includes(report.status)) return notFound();
      const destination = new URL(`${site}/`);
      destination.searchParams.set('report', reportToken!);
      if (ref) destination.searchParams.set('ref', ref);
      destination.hash = 'explore';
      const firstEvidence = (report.evidence || []).find((path) => /\.(jpe?g|png|webp)$/i.test(path));
      const image = `${url.origin}/image?kind=report&token=${encodeURIComponent(reportToken!)}&v=2`;
      const imageType = firstEvidence ? (/\.png$/i.test(firstEvidence) ? 'image/png' : /\.webp$/i.test(firstEvidence) ? 'image/webp' : 'image/jpeg') : 'image/png';
      return htmlPage({ title: `${report.title} | FixIt 9ja`, description: `See this community report on FixIt 9ja. Coverage: ${coverage(report)}.`, image, imageType, canonical: destination.toString(), redirect: destination.toString() });
    } catch (error) {
      return new Response(error instanceof Error ? error.message : 'Unable to create social preview.', { status: 502, headers: { 'content-type': 'text/plain; charset=utf-8' } });
    }
  },
};
