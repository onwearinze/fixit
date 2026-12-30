import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const PROJECT_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const PAGE_ID = Deno.env.get("FACEBOOK_PAGE_ID")!;
const PAGE_TOKEN = Deno.env.get("FACEBOOK_PAGE_ACCESS_TOKEN")!;
const CRON_SECRET = Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET")!;
const GRAPH_VERSION = "v27.0";
const BASE = PROJECT_URL.replace(/\/$/, "");

type Item = { id: string; title: string; description?: string | null; share_token: string; created_at: string };

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}
function clean(value: unknown, max: number) {
  return String(value ?? "").replace(/\s+/g, " ").trim().slice(0, max);
}
async function db(path: string, init: RequestInit = {}) {
  const response = await fetch(`${BASE}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
      Accept: "application/json",
      ...init.headers,
    },
    signal: AbortSignal.timeout(15000),
  });
  const raw = await response.text();
  if (!response.ok) throw new Error(`Database request failed (${response.status}): ${raw.slice(0, 300)}`);
  return raw ? JSON.parse(raw) : null;
}
async function getReports(): Promise<Item[]> {
  const q = new URLSearchParams({
    select: "id,title,description,share_token,created_at",
    share_token: "not.is.null",
    status: "not.in.(rejected,duplicate,archived)",
    order: "created_at.desc",
    limit: "20",
  });
  return await db(`needs?${q}`) as Item[];
}
async function getPolls(): Promise<Item[]> {
  const now = new Date().toISOString();
  const q = new URLSearchParams({
    select: "id,title,description,share_token,created_at",
    status: "eq.published",
    share_token: "not.is.null",
    starts_at: `lte.${now}`,
    or: `(ends_at.is.null,ends_at.gt.${now})`,
    order: "created_at.desc",
    limit: "5",
  });
  return await db(`voting_polls?${q}`) as Item[];
}
async function publish(item: Item, kind: "report" | "poll") {
  const url = new URL("https://fixit9ja.org/");
  url.searchParams.set(kind, item.share_token);
  url.searchParams.set("pv", "3");
  url.hash = kind === "poll" ? "voting" : "explore";
  const title = clean(item.title, 180);
  const description = clean(item.description, 700);
  const message = kind === "report"
    ? `Community report on FixIt 9ja: ${title}\n\n${description ? description + "\n\n" : ""}See the report and add your voice on FixIt.\n9ja is home, let's FixIt.`
    : `Have your say on FixIt 9ja: ${title}\n\n${description ? description + "\n\n" : ""}Read the poll and participate on FixIt.\n9ja is home, let's FixIt.`;
  const form = new URLSearchParams({ message, link: url.toString(), access_token: PAGE_TOKEN });
  const response = await fetch(`https://graph.facebook.com/${GRAPH_VERSION}/${encodeURIComponent(PAGE_ID)}/feed`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form,
    signal: AbortSignal.timeout(20000),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok || !result.id) throw new Error(`Facebook publish failed (${response.status}): ${JSON.stringify(result).slice(0, 500)}`);
  return { facebookPostId: String(result.id), permalink: url.toString() };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST required." }, 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!CRON_SECRET || auth !== `Bearer ${CRON_SECRET}`) return json({ error: "Unauthorized." }, 401);
  try {
    for (const [name, value] of Object.entries({ PROJECT_URL, SERVICE_KEY, PAGE_ID, PAGE_TOKEN })) {
      if (!value) throw new Error(`Missing Edge Function secret: ${name}`);
    }
    const stateRows = await db("fixit_fb_auto_publish_state?select=cycle_no&singleton=eq.true&limit=1") as Array<{cycle_no:number}>;
    let cycle = Number(stateRows?.[0]?.cycle_no ?? 1);
    const [reports, polls] = await Promise.all([getReports(), getPolls()]);
    const logged = await db(`fixit_fb_auto_publish_log?select=content_type,source_id&cycle_no=eq.${cycle}`) as Array<{content_type:string;source_id:string}>;
    const done = new Set(logged.map(x => `${x.content_type}:${x.source_id}`));
    let next: { item: Item; kind: "report" | "poll" } | null =
      reports.map(item => ({item,kind:"report" as const})).find(x => !done.has(`report:${x.item.id}`)) ?? null;
    if (!next) next = polls.map(item => ({item,kind:"poll" as const})).find(x => !done.has(`poll:${x.item.id}`)) ?? null;
    if (!next) {
      cycle += 1;
      await db("fixit_fb_auto_publish_state?singleton=eq.true", {
        method: "PATCH",
        headers: { Prefer: "return=minimal" },
        body: JSON.stringify({ cycle_no: cycle, updated_at: new Date().toISOString() }),
      });
      next = reports.length ? { item: reports[0], kind: "report" } : polls.length ? { item: polls[0], kind: "poll" } : null;
    }
    if (!next) return json({ success: true, message: "No shareable reports or active polls are available.", cycle });
    const posted = await publish(next.item, next.kind);
    await db("fixit_fb_auto_publish_log", {
      method: "POST",
      headers: { Prefer: "return=representation" },
      body: JSON.stringify({
        cycle_no: cycle,
        content_type: next.kind,
        source_id: next.item.id,
        facebook_post_id: posted.facebookPostId,
        permalink: posted.permalink,
      }),
    });
    return json({
      success: true,
      cycle,
      contentType: next.kind,
      sourceId: next.item.id,
      title: clean(next.item.title, 180),
      facebookPostId: posted.facebookPostId,
      reportsInCycle: reports.length,
      pollsInCycle: polls.length,
      publishedAt: new Date().toISOString(),
    });
  } catch (error) {
    console.error("FixIt Facebook hourly publisher failed:", error);
    return json({ success: false, error: error instanceof Error ? error.message : "Publisher failed." }, 500);
  }
});
