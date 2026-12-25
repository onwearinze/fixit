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

const SOCIAL_QUERY_TERMS = /\b(news|headline|current affairs|today|latest|recent|trending|what happened|happening|government|minister|president|governor|election|policy|protest|strike|security|incident|community|public service|infrastructure|electricity|power supply|water|road|school|hospital|Nigeria|Nigerian|viral|social media|TikTok|Reddit|YouTube)\b/i;

function tokens(value: string): string[] {
  return [...new Set((value.toLowerCase().match(/[a-z0-9]{3,}/g) || [])
    .filter(word => !["the", "and", "for", "with", "from", "that", "this", "what", "when", "where", "about", "today", "latest", "news"].includes(word)))].slice(0, 18);
}

function safeText(value: unknown, max: number): string {
  return typeof value === "string" ? value.replace(/\u0000/g, "").trim().slice(0, max) : "";
}

export async function loadSocialKnowledge(
  env: SocialEnv,
  message: string,
): Promise<KnowledgeEntry[]> {
  if (!SOCIAL_QUERY_TERMS.test(message) || !env.SUPABASE_SERVICE_ROLE_KEY) return [];

  try {
    const url = new URL(`${env.SUPABASE_URL.replace(/\/$/, "")}/rest/v1/fix_ai_social_posts`);
    url.searchParams.set("select", "id,platform,source_name,title,body,url,author,published_at,collected_at,classification");
    url.searchParams.set("published_at", `gte.${new Date(Date.now() - 14 * 86400000).toISOString()}`);
    url.searchParams.set("order", "published_at.desc");
    url.searchParams.set("limit", "60");

    const response = await fetch(url.toString(), {
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error(`Social retrieval failed: ${response.status}`);

    const rows = await response.json() as SocialRow[];
    const queryTokens = tokens(message);

    const ranked = rows.map(row => {
      const content = `${row.title} ${row.body} ${row.source_name || ""} ${row.platform}`.toLowerCase();
      const score = queryTokens.reduce((sum, token) => sum + (content.includes(token) ? 1 : 0), 0);
      return { row, score };
    }).filter(item => item.score > 0)
      .sort((a, b) => b.score - a.score || Date.parse(b.row.published_at || "") - Date.parse(a.row.published_at || ""))
      .slice(0, 6);

    return ranked.map(({ row }) => {
      const published = row.published_at ? new Date(row.published_at).toISOString() : "Publication date unavailable";
      const retrieved = row.collected_at ? new Date(row.collected_at).toISOString() : "Retrieval time unavailable";
      const title = safeText(row.title, 240) || `${row.platform} public post`;
      const excerpt = safeText(row.body, 1800);
      const source = safeText(row.source_name, 120) || row.platform;
      const author = safeText(row.author, 100);
      const url = safeText(row.url, 500);
      const classification = safeText(row.classification, 40) || "unclassified";

      return {
        id: `social-${row.platform}-${row.id}`,
        title: `Social evidence (${row.platform}) — ${title}`,
        text: [
          `Platform: ${row.platform}`,
          `Source/channel/community: ${source}`,
          author ? `Author: ${author}` : "",
          `Classification: ${classification}`,
          `Published: ${published}`,
          `Retrieved: ${retrieved}`,
          `URL: ${url}`,
          `Content (unverified user/platform material): ${excerpt}`,
        ].filter(Boolean).join("\n"),
        topics: ["social intelligence", "public discussion", "current affairs", row.platform],
        keywords: [...new Set([...queryTokens, row.platform, classification])],
      } satisfies KnowledgeEntry;
    });
  } catch (error) {
    console.error("Social intelligence retrieval unavailable:", error instanceof Error ? error.message : "unknown error");
    return [];
  }
}
