import type { KnowledgeEntry } from "./engine";

interface SocialEnv {
  SUPABASE_URL: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
}

interface SocialRow {
  id: string;
  platform: string;
  source_name: string | null;
  title: string;
  body: string;
  url: string;
  author: string | null;
  published_at: string | null;
  collected_at: string;
  classification: string;
}

const SOCIAL_QUERY_TERMS = /\b(?:news|headlines?|current affairs|today|tonight|latest|recent|breaking|trending|viral|what happened|what is happening|happening|public reaction|public opinion|people saying|social media|online discussion|public discussion|government|president|presidency|governor|senator|minister|ministry|election|politics|policy|legislation|protest|strike|security|insecurity|kidnapping|banditry|terrorism|violence|crime|police|military|court|economy|inflation|cost of living|prices|fuel|petrol|diesel|naira|exchange rate|business|trade|tax|budget|employment|jobs|education|school|university|health|hospital|electricity|power supply|blackout|outage|water|road|highway|bridge|transport|rail|airport|flood|weather|disaster|environment|community|infrastructure|public service|local government|state government|federal government|accountability|corruption|development|public project|Nigeria|Nigerian|Naija|YouTube|TikTok|Reddit|video|creator|channel|subreddit|posts?)\b/i;

const STOP_WORDS = new Set([
  "the", "and", "for", "with", "from", "that", "this", "what", "when",
  "where", "about", "today", "latest", "news", "how", "why", "who",
  "are", "was", "were", "has", "have", "had", "can", "could", "would",
  "should", "does", "did", "you", "your", "our", "their", "they",
]);

function tokens(value: string): string[] {
  return [...new Set(
    (value.toLowerCase().match(/[a-z0-9]{3,}/g) || [])
      .filter(word => !STOP_WORDS.has(word)),
  )].slice(0, 24);
}

function safeText(value: unknown, max: number): string {
  return typeof value === "string"
    ? value.replace(/\u0000/g, "").trim().slice(0, max)
    : "";
}

function timestamp(row: SocialRow): number {
  const published = row.published_at ? Date.parse(row.published_at) : Number.NaN;
  if (Number.isFinite(published)) return published;

  const collected = row.collected_at ? Date.parse(row.collected_at) : Number.NaN;
  return Number.isFinite(collected) ? collected : 0;
}

function platformKey(value: string): string {
  const normalized = value.toLowerCase();
  if (normalized.includes("youtube")) return "youtube";
  if (normalized.includes("tiktok")) return "tiktok";
  if (normalized.includes("reddit")) return "reddit";
  return normalized || "other";
}

export async function loadSocialKnowledge(
  env: SocialEnv,
  message: string,
): Promise<KnowledgeEntry[]> {
  if (!SOCIAL_QUERY_TERMS.test(message) || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return [];
  }

  try {
    const cutoff = Date.now() - 14 * 86400000;
    const url = new URL(
      `${env.SUPABASE_URL.replace(/\/$/, "")}/rest/v1/fix_ai_social_posts`,
    );

    url.searchParams.set(
      "select",
      "id,platform,source_name,title,body,url,author,published_at,collected_at,classification",
    );
    // Use collection time for ordering so rows without publication dates
    // are not silently excluded by a published_at filter.
    url.searchParams.set("order", "collected_at.desc");
    url.searchParams.set("limit", "150");

    const response = await fetch(url.toString(), {
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(10000),
    });

    if (!response.ok) {
      throw new Error(`Social retrieval failed: ${response.status}`);
    }

    const rows = await response.json() as SocialRow[];
    const queryTokens = tokens(message);

    const ranked = rows
      .filter(row => {
        const time = timestamp(row);
        return time > 0 && time >= cutoff && time <= Date.now() + 86400000;
      })
      .map(row => {
        const titleTokens = tokens(row.title || "");
        const bodyTokens = tokens(row.body || "");
        const sourceTokens = tokens(`${row.source_name || ""} ${row.platform}`);
        const titleSet = new Set(titleTokens);
        const bodySet = new Set(bodyTokens);
        const sourceSet = new Set(sourceTokens);

        const score = queryTokens.reduce((sum, token) => {
          if (titleSet.has(token)) return sum + 4;
          if (bodySet.has(token)) return sum + 1.5;
          if (sourceSet.has(token)) return sum + 1;
          return sum;
        }, 0);

        const ageHours = Math.max(0, (Date.now() - timestamp(row)) / 3600000);
        const freshness = Math.max(0, 1 - ageHours / (14 * 24));
        return { row, score, freshness, platform: platformKey(row.platform) };
      })
      .filter(item => item.score > 0)
      .sort((a, b) =>
        (b.score + b.freshness * 0.35) - (a.score + a.freshness * 0.35),
      );

    // First select relevant results across available platforms, then fill
    // remaining places by relevance. This prevents one platform monopolising
    // the evidence when YouTube, TikTok and Reddit all have matching posts.
    const selected: typeof ranked = [];
    const selectedIds = new Set<string>();
    const platformOrder = ["youtube", "tiktok", "reddit"];

    for (const platform of platformOrder) {
      const candidate = ranked.find(
        item => item.platform === platform && !selectedIds.has(item.row.id),
      );
      if (candidate) {
        selected.push(candidate);
        selectedIds.add(candidate.row.id);
      }
    }

    for (const item of ranked) {
      if (selected.length >= 12) break;
      if (selectedIds.has(item.row.id)) continue;

      const samePlatformCount = selected.filter(
        chosen => chosen.platform === item.platform,
      ).length;

      if (samePlatformCount >= 5) continue;
      selected.push(item);
      selectedIds.add(item.row.id);
    }

    const platformCounts = selected.reduce<Record<string, number>>(
      (counts, item) => {
        counts[item.platform] = (counts[item.platform] || 0) + 1;
        return counts;
      },
      {},
    );

    console.info("Fix AI social retrieval:", JSON.stringify({
      rowsChecked: rows.length,
      recentRows: ranked.length,
      selected: selected.length,
      platformCounts,
    }));

    return selected.map(({ row }) => {
      const publishedTime = row.published_at
        ? Date.parse(row.published_at)
        : Number.NaN;
      const published = Number.isFinite(publishedTime)
        ? new Date(publishedTime).toISOString()
        : "Publication date unavailable; recency is based on collection time";
      const collectedTime = row.collected_at
        ? Date.parse(row.collected_at)
        : Number.NaN;
      const retrieved = Number.isFinite(collectedTime)
        ? new Date(collectedTime).toISOString()
        : "Retrieval time unavailable";

      const title = safeText(row.title, 240) || `${row.platform} public post`;
      const excerpt = safeText(row.body, 1800);
      const source = safeText(row.source_name, 120) || row.platform;
      const author = safeText(row.author, 100);
      const articleUrl = safeText(row.url, 500);
      const classification = safeText(row.classification, 40) || "unclassified";
      const platform = platformKey(row.platform);

      return {
        id: `social-${platform}-${row.id}`,
        title: `Social evidence (${platform}) — ${title}`,
        text: [
          `Platform: ${platform}`,
          `Source/channel/community: ${source}`,
          author ? `Author: ${author}` : "",
          `Classification: ${classification}`,
          `Published: ${published}`,
          `Retrieved: ${retrieved}`,
          `URL: ${articleUrl}`,
          `Content (unverified user/platform material): ${excerpt}`,
        ].filter(Boolean).join("\n"),
        topics: [
          "social intelligence",
          "public discussion",
          "current affairs",
          "public opinion",
          platform,
        ],
        keywords: [...new Set([
          ...queryTokens,
          "social media", "public discussion", "public reaction",
          "public opinion", "current affairs", "news", "Nigeria",
          "Nigerian", "community", "government", "policy",
          "infrastructure", "security", "development", platform,
          classification,
        ])],
      } satisfies KnowledgeEntry;
    });
  } catch (error) {
    console.error(
      "Social intelligence retrieval unavailable:",
      error instanceof Error ? error.message : "unknown error",
    );
    return [];
  }
}
