import { answerFixIt, type ChatTurn } from "./engine";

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

      const result = answerFixIt({
        message,
        history,
        personalMemory,
      });

      return json({
        reply: result.reply,
        intent: result.intent,
        evidence: result.evidence,
        confidence: result.confidence,
        needsClarification: result.needsClarification,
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
