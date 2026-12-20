import { answerFixIt, type ChatTurn } from "./engine";
import type { KnowledgeEntry } from "./knowledge";
import { loadLiveContext } from "./live-data";

interface Env {
  SUPABASE_URL: string;
  SUPABASE_ANON_KEY: string;
  ALLOWED_ORIGINS: string;
}

interface User {
  id: string;
}

interface Settings {
  history_enabled: boolean;
  memory_enabled: boolean;
  personal_memory: string;
}

interface StoredMessage {
  role: "user" | "assistant";
  content: string;
}

const MAX_MESSAGE = 4000;
const JSON_HEADERS = {
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};

export function cors(origin: string, env: Env): Record<string, string> {
  const allowed = (env.ALLOWED_ORIGINS || "")
    .split(",").map(x => x.trim()).filter(Boolean);

  if (!origin || !allowed.includes(origin)) return {};

  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "Authorization, Content-Type",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin",
  };
}

function json(
  body: unknown,
  status: number,
  headers: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...JSON_HEADERS, ...headers },
  });
}

function apiUrl(env: Env, path: string): string {
  return `${env.SUPABASE_URL.replace(/\/$/, "")}${path}`;
}

async function loadPublicKnowledge(env: Env): Promise<KnowledgeEntry[]> {
  const headers = {
    apikey: env.SUPABASE_ANON_KEY,
    Accept: "application/json",
  };

  async function readPublicRows(
    table: string,
    params: Record<string, string>,
  ): Promise<Record<string, unknown>[]> {
    const url = new URL(apiUrl(env, `/rest/v1/${table}`));
    for (const [key, value] of Object.entries(params)) {
      url.searchParams.set(key, value);
    }

    const response = await fetch(url.toString(), { headers });
    if (!response.ok) return [];
    const rows = await response.json();
    return Array.isArray(rows) ? rows as Record<string, unknown>[] : [];
  }

  try {
    const [pages, videos] = await Promise.all([
      readPublicRows("site_content", {
        select: "content_key,title,body",
        published: "eq.true",
        content_key: "in.(about,completeguide)",
        limit: "2",
      }),
      readPublicRows("fixit_video_guides", {
        select: "title,description",
        is_published: "eq.true",
        order: "sort_order.asc",
        limit: "40",
      }),
    ]);

    const entries: KnowledgeEntry[] = [];

    for (const row of pages) {
      const key = String(row.content_key || "");
      if (key !== "about" && key !== "completeguide") continue;

      const title = String(row.title || (
        key === "about" ? "About FixIt 9ja" : "FixIt 9ja Complete Guide"
      ));
      const body = String(row.body || "").slice(0, 24000);
      if (!body.trim()) continue;

      entries.push({
        id: `public-${key}`,
        title,
        text: body,
        topics: [
          key,
          "public section",
          "FixIt",
          "platform",
          "community",
          "guide",
        ],
        keywords: [
          key,
          key === "about" ? "mission purpose about us" : "complete manual instructions chapters",
          "FixIt 9ja",
          "public information",
          "how to use FixIt",
        ],
      });
    }

    if (videos.length) {
      const descriptions = videos.map(row =>
        [row.title, row.description].filter(Boolean).join(" — ")
      ).join("\\n");

      entries.push({
        id: "public-how-it-works",
        title: "How It Works video guides",
        text: descriptions.slice(0, 12000),
        topics: ["how it works", "video guides", "tutorials", "walkthroughs"],
        keywords: ["video", "guide", "tutorial", "walkthrough", "learning centre"],
      });
    }


    const publicSections: KnowledgeEntry[] = [
      {
        id: "public-home",
        title: "FixIt 9ja Home",
        text: "FixIt 9ja is a Nigerian community participation platform. Its purpose is to help people identify local needs, make community issues visible, support credible reports, participate in civic research and follow public responses. Its slogan is 9ja is home, let's FixIt. Every community matters and every voice counts. FixIt is not a government emergency service and a report does not guarantee intervention or funding.",
        topics: ["home", "mission", "introduction", "platform"],
        keywords: ["home", "homepage", "mission", "purpose", "what is FixIt", "about FixIt", "Nigeria", "community"]
      },
      {
        id: "public-explore",
        title: "Explore community reports",
        text: "Explore allows visitors and members to browse public community-need reports. Reports can be searched and filtered by issue, category, location and status. Opening a report displays its description, location, available evidence, status, community support and challenges, together with applicable government responses and progress information. Supporting a report expresses community support; challenging it disputes its accuracy, location, duplication or status. Neither action alone proves whether a report is true.",
        topics: ["explore", "reports", "community", "support", "challenge"],
        keywords: ["explore", "browse", "search reports", "filter", "community needs", "report status", "support", "challenge"]
      },
      {
        id: "public-report",
        title: "Report a community need",
        text: "The Report section is for submitting genuine public or community needs. A report should have a clear and specific title, a factual description, the correct state and Local Government Area, and the appropriate community or ward when the report is community-scoped. Explain what is happening, where it is happening, who is affected and the urgency. Add relevant evidence where available. Do not submit fabricated, duplicate or malicious reports, or expose private personal information. Locality verification is required for restricted reporting actions.",
        topics: ["report", "reporting", "submission", "evidence", "location"],
        keywords: ["report a need", "submit report", "create report", "photograph", "upload evidence", "state", "LGA", "ward", "community"]
      },
      {
        id: "public-impact",
        title: "Impact and intervention tracker",
        text: "The Impact section presents community intervention projects and report-linked milestones. Published project information may include project title, summary, location, category, status, budget, funds raised, public partners, target date, evidence and dated progress updates. Report milestones may show planned, in-progress, completed or blocked work. A verified report is not automatically a funded project. Published figures are supplied through the platform and are not independently audited unless expressly stated. Project status and progress should be read as published records, not guarantees of completion.",
        topics: ["impact", "projects", "intervention", "funding", "milestones"],
        keywords: ["impact", "tracker", "project", "funding", "budget", "funds raised", "partner", "milestone", "progress", "completed"]
      },
      {
        id: "public-voting",
        title: "Voting, public polls and mock elections",
        text: "FixIt Voting contains public-issue polls and mock-election exercises. Polls may be scoped nationally, by state, LGA or community. Participation requires a signed-in account with locality verification and a locality matching the poll scope. Each eligible account may cast one ballot per poll. Individual ballots are private. Aggregate poll results are subject to FixIt's signed-in participant and administrator access rules. Small demographic or geographic groups may be suppressed to protect privacy. FixIt polls and mock elections are not official government election results or substitutes for elections conducted by authorised electoral bodies.",
        topics: ["voting", "polls", "elections", "ballots", "results"],
        keywords: ["voting", "poll", "polls", "mock election", "presidential", "ballot", "candidate", "results", "eligibility"]
      },
      {
        id: "public-privacy-policy",
        title: "Privacy Policy",
        text: "FixIt's Privacy Policy has an effective date of 3 December 2026. It explains the collection and use of account details, residence locality, optional gender, locality-verification GPS information when permission is granted, reports and evidence, support and challenge activity, voting records, profile photographs and basic technical or security information. Information is used to operate and secure accounts, verify locality, determine geographic eligibility, prevent abuse, publish reports, administer polls and produce aggregated civic research. GPS is requested when a user initiates locality verification or when the app rechecks an existing pending request. A mismatch does not automatically change declared residence; manual review may be available. Individual ballots and passwords are not public. Public reports and their locations, status and aggregate support information may be visible. FixIt states that it does not sell personal information. Supabase provides authentication, database and storage services. Account deletion removes credentials and directly linked personal profile data; reports may remain with author identity detached. A deleted account email is retained in a restricted anti-abuse record for seven days, then automatically deleted. Users may decline optional gender, deny GPS permission, avoid profile photographs and request account deletion. The platform is designed for adults. The full current policy is published in the Privacy section of FixIt 9ja.",
        topics: ["privacy", "personal information", "data protection", "GPS", "account deletion"],
        keywords: ["privacy policy", "data collected", "personal data", "GPS", "location data", "Supabase", "data sharing", "retention", "delete account", "seven days", "ballot privacy", "children"]
      },
      {
        id: "public-cookie-policy",
        title: "Cookie Policy",
        text: "FixIt's Cookie Policy has an effective date of 3 December 2026. It explains browser cookies and local storage. Essential authentication storage is used by Supabase to maintain signed-in sessions and refresh them. FixIt stores a notice preference so the notice does not appear on every visit. The browser may cache static application files to improve loading and support the installed web app. The current application does not intentionally set advertising cookies or use cross-site advertising trackers. Users can clear cookies and site data in browser settings or sign out. Clearing essential authentication storage may sign the user out; blocking it may prevent account features from working. The full current policy is published in the Cookie Policy section of FixIt 9ja.",
        topics: ["cookies", "browser storage", "authentication", "local storage"],
        keywords: ["cookie policy", "cookies", "local storage", "browser storage", "session", "advertising cookies", "trackers", "cache", "clear data"]
      },
      {
        id: "public-terms",
        title: "Terms of Service",
        text: "FixIt's Terms of Service have an effective date of 7 December 2026. They govern use of the website, community reporting tools, civic voting features and related services. Users must be at least 18 years old, provide accurate information, protect their credentials and must not operate multiple accounts to manipulate activity. Locality information must be truthful; verification establishes eligibility for specified locality-based functions and is not general identity certification. Users must have the right to submit content and must not submit false, malicious, unlawful or harmful material, expose another person's private information without a lawful basis, or impersonate people or institutions. Users retain ownership of submitted content while granting FixIt a non-exclusive, royalty-free licence to host, store, reproduce, display and process it as reasonably needed to operate, secure, moderate and promote the platform. Support, challenges and voting must be honest; civic polls and mock elections are not official elections or legally binding ballots. Restricted government-representative roles require application, evidence review and approval. Points and badges are platform recognition features, not cash, wages, investments or guaranteed rewards. FixIt may moderate content, restrict access, suspend accounts, revoke verification or special roles, and preserve or disclose information where legally required or necessary for security, fraud or serious harm. Users may request account deletion through available account controls. The Terms are subject to the competent courts of Nigeria, subject to mandatory legal protections. The full current Terms are published in the Terms of Service section of FixIt 9ja.",
        topics: ["terms", "terms of service", "rules", "eligibility", "acceptable use"],
        keywords: ["terms of service", "terms", "rules", "18 years", "age", "multiple accounts", "content licence", "moderation", "suspension", "Nigeria", "legal", "account deletion"]
      }
    ];

    entries.push(...publicSections);
    return entries;
  } catch {
    // The fixed local knowledge base remains available if public reads fail.
    return [];
  }
}

async function verifyUser(
  env: Env,
  authorization: string,
): Promise<User | null> {
  try {
    const response = await fetch(apiUrl(env, "/auth/v1/user"), {
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        Authorization: authorization,
      },
    });

    if (!response.ok) return null;

    const user = await response.json() as {
      id?: string;
      is_anonymous?: boolean;
    };

    return user.id && !user.is_anonymous ? { id: user.id } : null;
  } catch {
    return null;
  }
}

async function loadSettings(
  env: Env,
  authorization: string,
  userId: string,
): Promise<Settings> {
  const url = new URL(apiUrl(env, "/rest/v1/fix_ai_user_settings"));
  url.searchParams.set(
    "select",
    "history_enabled,memory_enabled,personal_memory",
  );
  url.searchParams.set("user_id", `eq.${userId}`);
  url.searchParams.set("limit", "1");

  const response = await fetch(url.toString(), {
    headers: {
      apikey: env.SUPABASE_ANON_KEY,
      Authorization: authorization,
      Accept: "application/json",
    },
  });

  if (!response.ok) {
    throw new Error("Private settings could not be verified.");
  }

  const rows = await response.json() as Settings[];

  return rows[0] || {
    history_enabled: false,
    memory_enabled: false,
    personal_memory: "",
  };
}

async function loadPrivateHistory(
  env: Env,
  authorization: string,
  userId: string,
  conversationId: string,
): Promise<ChatTurn[]> {
  const url = new URL(apiUrl(env, "/rest/v1/fix_ai_messages"));
  url.searchParams.set("select", "role,content");
  url.searchParams.set("user_id", `eq.${userId}`);
  url.searchParams.set("conversation_id", `eq.${conversationId}`);
  url.searchParams.set("order", "created_at.desc");
  url.searchParams.set("limit", "13");

  const response = await fetch(url.toString(), {
    headers: {
      apikey: env.SUPABASE_ANON_KEY,
      Authorization: authorization,
      Accept: "application/json",
    },
  });

  if (!response.ok) {
    throw new Error("Private conversation history could not be verified.");
  }

  const rows = await response.json() as StoredMessage[];

  // The component saves the current user message before requesting a reply.
  // Exclude that final message from the preceding conversation context.
  const chronological = rows
    .filter(row =>
      (row.role === "user" || row.role === "assistant") &&
      typeof row.content === "string"
    )
    .reverse();

  if (chronological.at(-1)?.role === "user") {
    chronological.pop();
  }

  return chronological.slice(-12).map(row => ({
    role: row.role,
    content: row.content.slice(0, 2000),
  }));
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const origin = request.headers.get("Origin") || "";
    const headers = cors(origin, env);

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers });
    }

    if (request.method !== "POST") {
      return json({ error: "Method not allowed." }, 405, headers);
    }

    if (!headers["Access-Control-Allow-Origin"]) {
      return json({ error: "Origin not allowed." }, 403);
    }

    if (!env.SUPABASE_URL || !env.SUPABASE_ANON_KEY) {
      return json({ error: "Fix is not configured yet." }, 503, headers);
    }

    const authorization = request.headers.get("Authorization") || "";

    if (!/^Bearer\s+\S+$/i.test(authorization)) {
      return json({
        error: "A valid signed-in FixIt account is required.",
      }, 401, headers);
    }

    try {
      const user = await verifyUser(env, authorization);

      if (!user) {
        return json({
          error: "A valid signed-in FixIt account is required.",
        }, 401, headers);
      }

      if (!request.headers.get("Content-Type")?.toLowerCase().startsWith("application/json")) {
        return json({ error: "Content-Type must be application/json." }, 415, headers);
      }

      const contentLength = Number(request.headers.get("Content-Length") || 0);
      if (Number.isFinite(contentLength) && contentLength > 32_000) {
        return json({ error: "Request is too large." }, 413, headers);
      }

      if (!request.body) {
        return json({ error: "Request body is required." }, 400, headers);
      }

      const reader = request.body.getReader();
      const chunks: Uint8Array[] = [];
      let totalBytes = 0;

      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          totalBytes += value.byteLength;

          if (totalBytes > 32_000) {
            await reader.cancel();
            return json({ error: "Request is too large." }, 413, headers);
          }

          chunks.push(value);
        }
      } finally {
        reader.releaseLock();
      }

      const bodyBytes = new Uint8Array(totalBytes);
      let offset = 0;
      for (const chunk of chunks) {
        bodyBytes.set(chunk, offset);
        offset += chunk.byteLength;
      }

      let body: { message?: unknown; conversationId?: unknown };
      try {
        body = JSON.parse(new TextDecoder().decode(bodyBytes));
      } catch {
        return json({ error: "Invalid JSON request body." }, 400, headers);
      }
      const conversationId = typeof body.conversationId === "string"
        ? body.conversationId
        : "";

      if (
        body.conversationId != null &&
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(conversationId)
      ) {
        return json({ error: "Invalid conversation." }, 400, headers);
      }

      const message = typeof body.message === "string"
        ? body.message.trim()
        : "";

      if (!message || message.length > MAX_MESSAGE) {
        return json({
          error: "Enter a message of 1–4000 characters.",
        }, 400, headers);
      }

      // Enforce an atomic per-user request limit using the caller's JWT.
      const rateResponse = await fetch(
        apiUrl(env, "/rest/v1/rpc/fix_ai_allow_request"),
        {
          method: "POST",
          headers: {
            apikey: env.SUPABASE_ANON_KEY,
            Authorization: authorization,
            "Content-Type": "application/json",
          },
          body: "{}",
        },
      );

      if (!rateResponse.ok) {
        throw new Error("Fix request protection could not be verified.");
      }

      const allowed = await rateResponse.json();
      if (allowed !== true) {
        return json(
          { error: "You've reached the Fix request limit. Please try again in a minute." },
          429,
          { ...headers, "Retry-After": "60" },
        );
      }

      // All private context is loaded server-side under the caller's JWT.
      const settings = await loadSettings(env, authorization, user.id);

      const personalMemory =
        settings.memory_enabled === true &&
        typeof settings.personal_memory === "string"
          ? settings.personal_memory.slice(0, 2000)
          : "";

      const history = settings.history_enabled === true && conversationId
        ? await loadPrivateHistory(env, authorization, user.id, conversationId)
        : [];

      const publicKnowledge = await loadPublicKnowledge(env);
      const liveData = await loadLiveContext(env, message);

      if (liveData.status === "unavailable") {
        return json({
          reply: "I couldn't verify the current public FixIt records because the live data source is temporarily unavailable. I won't guess about current reports, projects or polls. Please try again shortly.",
          intent: "live-data-unavailable",
          evidence: [],
          confidence: 0.1,
          needsClarification: false,
          liveDataStatus: "unavailable",
        }, 200, headers);
      }

      const liveKnowledge: KnowledgeEntry[] =
        liveData.status === "available" && liveData.text
          ? [{
              id: "live-fixit-public-data",
              title: "Current public FixIt reports, projects and polls",
              text: liveData.text,
              topics: ["reports", "impact", "projects", "polls", "voting", "live public data"],
              keywords: [...new Set((message.toLowerCase().match(/[a-z0-9]{3,}/g) || []))],
            }]
          : [];

      const result = answerFixIt({
        message,
        history,
        personalMemory,
        publicKnowledge: [...publicKnowledge, ...liveKnowledge],
      });

      return json({
        reply: result.reply,
        intent: result.intent,
        evidence: result.evidence,
        confidence: result.confidence,
        needsClarification: result.needsClarification,
        liveDataStatus: liveData.status,
        liveDataUpdatedAt: liveData.updatedAt || null,
      }, 200, headers);

    } catch (error) {
      console.error(
        "Fix request failed:",
        error instanceof Error ? error.message : "unknown error",
      );

      return json({
        error: "Fix is temporarily unavailable. Please try again shortly.",
      }, 500, headers);
    }
  },
};
