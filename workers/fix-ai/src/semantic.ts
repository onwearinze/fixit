import type { KnowledgeEntry } from "./engine";

const EMBEDDING_MODEL = "@cf/baai/bge-small-en-v1.5";
const VECTOR_DIMENSIONS = 384;
const MAX_CHUNK_CHARS = 1800;

type Env = {
  SUPABASE_URL: string;
  SUPABASE_ANON_KEY: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  AI: {
    run(model: string, input: { text: string | string[] }): Promise<unknown>;
  };
};

type Embedded = { data?: number[][] };

type SemanticRow = {
  chunk_id: string;
  source_type: string;
  source_id: string;
  title: string;
  content: string;
  similarity: number;
};

type IndexChunk = {
  chunk_id: string;
  source_type: "manual" | "site_content" | "video_guide";
  source_id: string;
  title: string;
  content: string;
  content_hash: string;
  embedding: number[];
};

function apiUrl(env: Env, path: string): string {
  return `${env.SUPABASE_URL.replace(/\/$/, "")}${path}`;
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );

  return [...new Uint8Array(digest)]
    .map(byte => byte.toString(16).padStart(2, "0"))
    .join("");
}

function splitText(text: string): string[] {
  const paragraphs = text.replace(/\r\n/g, "\n").split(/\n\s*\n/);
  const chunks: string[] = [];
  let current = "";

  for (const raw of paragraphs) {
    let paragraph = raw.trim();
    if (!paragraph) continue;

    while (paragraph.length > MAX_CHUNK_CHARS) {
      if (current) {
        chunks.push(current);
        current = "";
      }

      chunks.push(paragraph.slice(0, MAX_CHUNK_CHARS));
      paragraph = paragraph.slice(MAX_CHUNK_CHARS);
    }

    if (current.length + paragraph.length + 2 > MAX_CHUNK_CHARS) {
      if (current) chunks.push(current);
      current = paragraph;
    } else {
      current = current ? `${current}\n\n${paragraph}` : paragraph;
    }
  }

  if (current) chunks.push(current);
  return chunks;
}

async function embed(env: Env, texts: string[]): Promise<number[][]> {
  const raw = await env.AI.run(EMBEDDING_MODEL, { text: texts });
  const data = (raw as Embedded)?.data;

  if (!Array.isArray(data) || data.length !== texts.length) {
    throw new Error("Embedding model returned an unexpected response.");
  }

  for (const vector of data) {
    if (
      !Array.isArray(vector) ||
      vector.length !== VECTOR_DIMENSIONS ||
      vector.some(value => !Number.isFinite(value))
    ) {
      throw new Error("Embedding model returned an invalid vector.");
    }
  }

  return data;
}

function sourceType(entry: KnowledgeEntry): IndexChunk["source_type"] {
  if (entry.id.startsWith("published-site-")) return "site_content";
  if (entry.id === "published-fixit-video-guides") return "video_guide";
  return "manual";
}

export async function reindexKnowledge(
  env: Env,
  entries: KnowledgeEntry[],
): Promise<number> {
  if (!env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error("Knowledge indexing is not configured.");
  }

  const prepared: Array<Omit<IndexChunk, "embedding">> = [];

  for (const entry of entries) {
    const parts = splitText(entry.text);

    for (let index = 0; index < parts.length; index++) {
      const content = parts[index];
      const identity = `${entry.id}:${entry.title}:${index + 1}:${content}`;

      prepared.push({
        chunk_id: await sha256(identity),
        source_type: sourceType(entry),
        source_id: entry.id,
        title: entry.title,
        content,
        content_hash: await sha256(content),
      });
    }
  }

  const uniquePrepared = Array.from(
    new Map(prepared.map(item => [item.chunk_id, item])).values(),
  );

  if (!uniquePrepared.length) {
    throw new Error("No public knowledge was available to index.");
  }

  const chunks: IndexChunk[] = [];

  for (let offset = 0; offset < uniquePrepared.length; offset += 8) {
    const batch = uniquePrepared.slice(offset, offset + 8);
    const vectors = await embed(
      env,
      batch.map(item => `${item.title}\n\n${item.content}`),
    );

    batch.forEach((item, index) => {
      chunks.push({ ...item, embedding: vectors[index] });
    });
  }

  const response = await fetch(
    apiUrl(env, "/rest/v1/rpc/replace_fix_ai_knowledge_chunks"),
    {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({ chunks }),
    },
  );

  if (!response.ok) {
    const detail = await response.text();
    console.error(
      "Supabase knowledge index write failed:",
      response.status,
      detail.slice(0, 2000),
    );
    throw new Error(
      `Supabase knowledge index write failed (${response.status}): ${detail.slice(0, 500)}`,
    );
  }

  const count = await response.json() as number;
  return Number.isFinite(count) ? count : chunks.length;
}

export async function searchSemanticKnowledge(
  env: Env,
  authorization: string,
  query: string,
): Promise<KnowledgeEntry[]> {
  const vectors = await embed(env, [query]);
  const vector = vectors[0];

  const response = await fetch(
    apiUrl(env, "/rest/v1/rpc/search_fix_ai_knowledge"),
    {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        Authorization: authorization,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        query_embedding: `[${vector.join(",")}]`,
        match_count: 8,
      }),
    },
  );

  if (!response.ok) {
    console.error("Semantic knowledge search failed:", response.status);
    throw new Error("Semantic knowledge search is temporarily unavailable.");
  }

  const rows = await response.json() as SemanticRow[];

  const seenChunks = new Set<string>();
  const sourceCounts = new Map<string, number>();

  return rows
    .filter(row =>
      typeof row.content === "string" &&
      row.content.trim().length >= 80 &&
      Number.isFinite(Number(row.similarity)) &&
      Number(row.similarity) >= 0.38
    )
    .sort((a, b) => Number(b.similarity) - Number(a.similarity))
    .filter(row => {
      if (seenChunks.has(row.chunk_id)) return false;

      const count = sourceCounts.get(row.source_id) || 0;
      if (count >= 2) return false;

      seenChunks.add(row.chunk_id);
      sourceCounts.set(row.source_id, count + 1);
      return true;
    })
    .slice(0, 5)
    .map(row => ({
      id: `semantic-${row.chunk_id}`,
      title: row.title,
      text: row.content,
      topics: ["semantic retrieval", row.source_type],
      keywords: [],
      semanticScore: Number(row.similarity),
    }));
}
