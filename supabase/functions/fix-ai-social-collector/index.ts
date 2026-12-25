import "jsr:@supabase/functions-js/edge-runtime.d.ts";

type Platform = "youtube" | "tiktok" | "reddit";
type CollectionStatus = "success" | "no_results" | "provider_error" | "request_error" | "skipped";
type Source = {
  id: string; platform: Platform; source_type: string; source_key: string;
  query: string; display_name: string; priority: number;
  last_collected_at: string | null;
};
type SocialPost = {
  platform: Platform; external_id: string; source_id: string; source_name: string;
  title: string; body: string; url: string; author: string | null;
  published_at: string | null; collected_at: string;
  engagement: Record<string, number>; classification: string;
  metadata: Record<string, unknown>;
};

const MONID_BASE = "https://api.monid.ai";
const MAX_RESULTS_PER_SOURCE = 5;
const MAX_SOURCES_PER_RUN = 8;
const MAX_DAILY_CALLS = 150;
const MAX_POLL_ATTEMPTS = 20;
const POLL_INTERVAL_MS = 3000;
const MAX_BODY_LENGTH = 6000;
const ALLOWED_PLATFORMS = new Set<Platform>(["youtube", "tiktok", "reddit"]);

function json(body: unknown, status = 200, extraHeaders: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), { status, headers: {
    "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff", ...extraHeaders,
  }});
}
function requiredEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing server secret: ${name}`);
  return value;
}
function obj(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : {};
}
function str(value: unknown): string { return typeof value === "string" || typeof value === "number" ? String(value).trim() : ""; }
function num(value: unknown): number { const n = Number(value); return Number.isFinite(n) ? n : 0; }
function date(value: unknown): string | null {
  const raw = str(value); if (!raw) return null;
  const n = Date.parse(raw); if (!Number.isFinite(n) || n > Date.now() + 86400000) return null;
  return new Date(n).toISOString();
}
function url(value: unknown): string {
  try { const parsed = new URL(str(value)); return parsed.protocol === "https:" || parsed.protocol === "http:" ? parsed.toString() : ""; }
  catch { return ""; }
}
function extractItems(value: unknown, depth = 0): Record<string, unknown>[] {
  if (depth > 5 || value == null) return [];
  if (Array.isArray(value)) return value.map(obj).filter(x => Object.keys(x).length > 0);
  const item = obj(value);
  for (const key of ["items", "results", "videos", "posts", "data", "output", "result"]) {
    const found = extractItems(item[key], depth + 1); if (found.length) return found;
  }
  return item.id || item.videoId || item.video_id || item.url || item.permalink ? [item] : [];
}
function normalizePost(platform: Platform, source: Source, item: Record<string, unknown>): SocialPost | null {
  const externalId = str(item.id ?? item.videoId ?? item.video_id ?? item.postId ?? item.post_id);
  const postUrl = url(item.url ?? item.permalink ?? item.videoUrl ?? item.video_url);
  if (!externalId || !postUrl) return null;
  const authorObj = obj(item.author); const channelObj = obj(item.channel);
  const title = str(item.title ?? item.description ?? item.text ?? item.caption).slice(0, 1000);
  const body = str(item.text ?? item.description ?? item.caption ?? item.title).slice(0, MAX_BODY_LENGTH);
  const author = str(item.authorName ?? item.author_name ?? authorObj.name ?? authorObj.username ?? item.username ?? item.channelName ?? channelObj.name ?? item.subreddit) || null;
  const published = date(item.postedAt ?? item.publishedAt ?? item.published_at ?? item.createdAt ?? item.created_at ?? item.created);
  const engagement: Record<string, number> = {};
  for (const [key, value] of Object.entries({
    views: item.views, likes: item.likes ?? item.likeCount ?? item.like_count,
    comments: item.comments ?? item.commentCount ?? item.comment_count,
    shares: item.shares ?? item.shareCount ?? item.share_count, score: item.score,
  })) if (value !== undefined && value !== null) engagement[key] = num(value);
  return {
    platform, external_id: externalId, source_id: source.id, source_name: source.display_name,
    title: title || `${platform} post`, body, url: postUrl, author, published_at: published,
    collected_at: new Date().toISOString(), engagement, classification: "unclassified",
    metadata: { source_key: source.source_key, source_type: source.source_type,
      thumbnail_url: url(item.thumbnailUrl ?? item.thumbnail),
      duration_seconds: num(item.durationSeconds ?? item.duration_seconds) || null,
      platform_subreddit: str(item.subreddit) || null },
  };
}

async function supabase(path: string, init: RequestInit = {}): Promise<{ data: unknown; headers: Headers }> {
  const base = requiredEnv("SUPABASE_URL").replace(/\/$/, "");
  const key = requiredEnv("SUPABASE_SERVICE_ROLE_KEY");
  const response = await fetch(`${base}${path}`, { ...init, headers: {
    apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json",
    Accept: "application/json", ...init.headers,
  }, signal: AbortSignal.timeout(12000) });
  const text = await response.text();
  if (!response.ok) throw new Error(`Supabase request failed (${response.status}): ${text.slice(0, 300)}`);
  let data: unknown = null; try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  return { data, headers: response.headers };
}
async function loadSources(): Promise<Source[]> {
  const q = new URLSearchParams({ select: "id,platform,source_type,source_key,query,display_name,priority,last_collected_at", enabled: "eq.true", order: "last_collected_at.asc.nullsfirst,priority.asc", limit: String(MAX_SOURCES_PER_RUN) });
  const { data } = await supabase(`/rest/v1/fix_ai_social_sources?${q}`);
  if (!Array.isArray(data)) return [];
  return data.map(obj).filter(row => typeof row.id === "string" && typeof row.source_key === "string" && typeof row.query === "string" && ALLOWED_PLATFORMS.has(row.platform as Platform)) as unknown as Source[];
}
function endpointFor(platform: Platform): string {
  return platform === "youtube" ? "/free/youtube/search" : platform === "tiktok" ? "/free/tiktok/search" : "/free/reddit/search";
}
function inputFor(source: Source): Record<string, unknown> {
  if (source.platform === "youtube") return { query: source.query, limit: MAX_RESULTS_PER_SOURCE };
  if (source.platform === "tiktok") return { query: source.query, limit: MAX_RESULTS_PER_SOURCE, postedWithin: "this-week", sortBy: "date-posted" };
  return { query: source.query, limit: MAX_RESULTS_PER_SOURCE, postedWithin: "this-month", sort: "new" };
}
async function monid(path: string, init: RequestInit): Promise<{ response: Response; data: Record<string, unknown> }> {
  const response = await fetch(`${MONID_BASE}${path}`, { ...init, headers: {
    Authorization: `Bearer ${requiredEnv("FREEAPI_API_KEY")}`, "Content-Type": "application/json", Accept: "application/json", ...init.headers,
  }, signal: AbortSignal.timeout(15000) });
  const data = obj(await response.json().catch(() => ({})));
  return { response, data };
}
async function runMonid(source: Source, endpoint: string): Promise<{ output: unknown; runId: string | null; providerStatus: number }> {
  const started = await monid("/v1/run", { method: "POST", body: JSON.stringify({ provider: "sft", endpoint, input: { body: inputFor(source) } }) });
  if (started.response.status !== 200 && started.response.status !== 202) throw new Error(`Monid request failed (${started.response.status}): ${JSON.stringify(started.data).slice(0, 300)}`);
  let result = started.data;
  const runId = str(result.runId) || null;
  if (started.response.status === 202) {
    if (!runId) throw new Error("Monid returned HTTP 202 without a run ID.");
    let complete = false;
    for (let attempt = 0; attempt < MAX_POLL_ATTEMPTS; attempt++) {
      await new Promise(resolve => setTimeout(resolve, POLL_INTERVAL_MS));
      const poll = await monid(`/v1/runs/${encodeURIComponent(runId)}`, { method: "GET" });
      if (!poll.response.ok) throw new Error(`Monid polling failed (${poll.response.status}): ${JSON.stringify(poll.data).slice(0, 250)}`);
      result = poll.data;
      const status = str(result.status).toUpperCase();
      if (status === "COMPLETED") { complete = true; break; }
      if (status === "FAILED" || status === "CANCELLED" || status === "EXPIRED") throw new Error(`Monid run ended with status ${status}.`);
    }
    if (!complete) throw new Error(`Monid run ${runId} did not complete before polling timeout.`);
  }
  const provider = obj(result.providerResponse);
  const providerStatus = num(provider.httpStatus) || 200;
  return { output: result.output ?? provider.output ?? provider.data ?? null, runId, providerStatus };
}
async function writeLog(input: { source: Source; endpoint: string; status: CollectionStatus; count?: number; runId?: string | null; providerStatus?: number | null; error?: string }): Promise<void> {
  await supabase("/rest/v1/fix_ai_social_collection_logs", { method: "POST", headers: { Prefer: "return=minimal" }, body: JSON.stringify({
    source_id: input.source.id, platform: input.source.platform, endpoint: input.endpoint, status: input.status,
    result_count: input.count ?? 0, run_id: input.runId ?? null,
    provider_http_status: input.providerStatus ?? null, error_message: input.error?.slice(0, 500) ?? null,
  }) });
}
async function touchSource(source: Source): Promise<void> {
  try {
    const now = new Date().toISOString();
    await supabase(`/rest/v1/fix_ai_social_sources?id=eq.${encodeURIComponent(source.id)}`, {
      method: "PATCH",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify({ last_collected_at: now, updated_at: now }),
    });
  } catch (error) {
    console.error("Could not update social source collection time:", error instanceof Error ? error.message : "unknown error");
  }
}

async function dailyUsage(): Promise<number> {
  const midnight = new Date(); midnight.setUTCHours(0, 0, 0, 0);
  const q = new URLSearchParams({ select: "id", created_at: `gte.${midnight.toISOString()}`, limit: String(MAX_DAILY_CALLS + 1) });
  const { data } = await supabase(`/rest/v1/fix_ai_social_collection_logs?${q}`);
  return Array.isArray(data) ? data.length : MAX_DAILY_CALLS;
}
async function collect(source: Source): Promise<{ source: string; platform: Platform; status: CollectionStatus; count: number; error?: string }> {
  const endpoint = endpointFor(source.platform); let runId: string | null = null; let providerStatus = 0;
  try {
    const result = await runMonid(source, endpoint); runId = result.runId; providerStatus = result.providerStatus;
    if (providerStatus === 404) {
      await writeLog({ source, endpoint, status: "no_results", runId, providerStatus });
      await touchSource(source);
      return { source: source.source_key, platform: source.platform, status: "no_results", count: 0 };
    }
    if (providerStatus < 200 || providerStatus >= 300) {
      const error = `Monid provider returned HTTP ${providerStatus}`;
      await writeLog({ source, endpoint, status: "provider_error", runId, providerStatus, error });
      await touchSource(source);
      return { source: source.source_key, platform: source.platform, status: "provider_error", count: 0, error };
    }
    const posts = extractItems(result.output).map(item => normalizePost(source.platform, source, item)).filter((post): post is SocialPost => post !== null);
    if (posts.length) await supabase("/rest/v1/fix_ai_social_posts?on_conflict=platform,external_id", { method: "POST", headers: { Prefer: "resolution=merge-duplicates,return=minimal" }, body: JSON.stringify(posts) });
    const status: CollectionStatus = posts.length ? "success" : "no_results";
    await writeLog({ source, endpoint, status, count: posts.length, runId, providerStatus });
    await touchSource(source);
    return { source: source.source_key, platform: source.platform, status, count: posts.length };
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unknown collection error";
    try { await writeLog({ source, endpoint, status: "request_error", runId, providerStatus: providerStatus || null, error: message }); }
    catch (logError) { console.error("Could not write collection error log:", logError); }
    await touchSource(source);
    return { source: source.source_key, platform: source.platform, status: "request_error", count: 0, error: message.slice(0, 300) };
  }
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("Origin") || "";
  const allowedOrigins = new Set([
    "https://fixit9ja.org",
    "https://www.fixit9ja.org",
    "https://localhost",
    "http://localhost",
    "http://localhost:5173",
    "capacitor://localhost",
  ]);

  if (origin && !allowedOrigins.has(origin)) {
    return json({ error: "Origin not allowed." }, 403);
  }

  const corsHeaders: Record<string, string> = origin ? {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin",
  } : {};

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  const respond = (body: unknown, status = 200) => json(body, status, corsHeaders);

  if (request.method !== "POST") {
    return respond({ error: "Method not allowed." }, 405);
  }

  try {
    requiredEnv("SUPABASE_URL");
    const serviceKey = requiredEnv("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = requiredEnv("SUPABASE_ANON_KEY");
    requiredEnv("FREEAPI_API_KEY");

    const authorization = request.headers.get("Authorization") || "";
    const tokenMatch = authorization.match(/^Bearer\s+(.+)$/i);
    const userToken = tokenMatch?.[1]?.trim();

    if (!userToken) return respond({ error: "Authentication required." }, 401);

    const base = requiredEnv("SUPABASE_URL").replace(/\/$/, "");
    const authResponse = await fetch(`${base}/auth/v1/user`, {
      headers: {
        apikey: anonKey,
        Authorization: `Bearer ${userToken}`,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(10000),
    });

    if (!authResponse.ok) {
      return respond({ error: "Your session is invalid or has expired." }, 401);
    }

    const authUser = obj(await authResponse.json().catch(() => ({})));
    const userId = str(authUser.id);

    if (!userId) return respond({ error: "Unable to verify your account." }, 401);

    const profileResult = await supabase(
      `/rest/v1/profiles?id=eq.${encodeURIComponent(userId)}&select=role&limit=1`
    );
    const profiles = Array.isArray(profileResult.data) ? profileResult.data : [];
    const profile = obj(profiles[0]);

    if (str(profile.role) !== "admin") {
      return respond({ error: "Administrator access required." }, 403);
    }

    const used = await dailyUsage();

    if (used >= MAX_DAILY_CALLS) {
      return respond({
        success: false,
        message: "Daily social API safety limit reached.",
        dailyCallsRecorded: used,
        dailyLimit: MAX_DAILY_CALLS,
      }, 429);
    }

    const sources = await loadSources();
    const results: Awaited<ReturnType<typeof collect>>[] = [];

    for (const source of sources) {
      if (await dailyUsage() >= MAX_DAILY_CALLS) break;
      results.push(await collect(source));
    }

    const successful = results.filter(x => x.status === "success").length;
    const noResults = results.filter(x => x.status === "no_results").length;
    const failed = results.filter(
      x => x.status === "provider_error" || x.status === "request_error"
    ).length;

    return respond({
      success: failed === 0,
      processed: results.length,
      successful,
      noResults,
      failed,
      collectedPosts: results.reduce((sum, x) => sum + x.count, 0),
      dailyCallsRecorded: await dailyUsage(),
      dailyLimit: MAX_DAILY_CALLS,
      results,
      completedAt: new Date().toISOString(),
    });
  } catch (error) {
    console.error(
      "Fix AI social collector failed:",
      error instanceof Error ? error.message : "Unknown error"
    );
    return respond({
      success: false,
      error: "Social collection could not be completed.",
    }, 500);
  }
});
