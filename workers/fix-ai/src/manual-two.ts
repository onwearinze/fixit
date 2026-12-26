import type { KnowledgeEntry } from "./engine";

const MODEL = "@cf/baai/bge-small-en-v1.5";
const DIMENSIONS = 384;
const CHUNK_SIZE = 1800;
const PAGE_SIZE = 500;

type Env = {
  SUPABASE_URL: string;
  SUPABASE_ANON_KEY: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  AI: { run(model: string, input: { text: string | string[] }): Promise<unknown> };
};

type Row = Record<string, unknown>;
type Entry = {
  source_type: string;
  source_id: string;
  title: string;
  text: string;
};
type Chunk = Entry & {
  chunk_id: string;
  content: string;
  content_hash: string;
  embedding: number[];
};

const base = (env: Env) => env.SUPABASE_URL.replace(/\/$/, "");

function diagnosticBody(body: string): string {
  return body
    .replace(
      /(authorization|apikey|service_role|access_token|refresh_token|password|secret)(["'\s:=]+)[^"'\s,}]+/gi,
      "$1$2[redacted]",
    )
    .slice(0, 1000);
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

async function readPublic(
  env: Env,
  runId: string,
  table: string,
  params: Record<string, string>,
): Promise<Row[]> {
  const rows: Row[] = [];

  for (let offset = 0; ; offset += PAGE_SIZE) {
    const url = new URL(`${base(env)}/rest/v1/${table}`);
    for (const [key, value] of Object.entries(params)) {
      url.searchParams.set(key, value);
    }
    url.searchParams.set("limit", String(PAGE_SIZE));
    url.searchParams.set("offset", String(offset));

    const response = await fetch(url, {
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(20000),
    });

    if (!response.ok) {
      const body = diagnosticBody(await response.text());
      console.error("Manual 2 source read failed:", JSON.stringify({
        runId,
        table,
        status: response.status,
        offset,
        response: body || "(empty response body)",
      }));
      throw new Error(
        `Manual 2 read failed: ${table} (${response.status}): ${body || "empty response body"}`,
      );
    }

    const page = await response.json() as Row[];
    if (!Array.isArray(page)) throw new Error(`Invalid ${table} response`);

    rows.push(...page);
    if (page.length < PAGE_SIZE) break;
    if (offset >= 10000) throw new Error(`Pagination limit reached: ${table}`);
  }

  console.info("Manual 2 source read completed:", JSON.stringify({
    runId,
    table,
    rows: rows.length,
    pages: Math.max(1, Math.ceil(rows.length / PAGE_SIZE)),
  }));

  return rows;
}

function clean(value: unknown, max = 4000): string {
  if (value == null) return "";
  return String(value)
    .replace(/<[^>]*>/g, " ")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[email redacted]")
    .replace(/(?:\+?\d[\d\s().-]{7,}\d)/g, "[phone redacted]")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, max);
}

function field(row: Row, key: string, max = 3000): string {
  return clean(row[key], max);
}

function entriesFrom(
  rows: Row[],
  type: string,
  prefix: string,
  titleKey: string,
  fields: Array<[string, string, number?]>,
): Entry[] {
  return rows.flatMap((row, i) => {
    const title = field(row, titleKey, 240) || `${type} ${i + 1}`;
    const details = fields
      .map(([label, key, max]) => {
        const v = field(row, key, max);
        return v ? `${label}: ${v}` : "";
      })
      .filter(Boolean);

    if (!details.length) return [];

    return [{
      source_type: type,
      source_id: `${prefix}:${String(row.id ?? i)}`,
      title,
      text: details.join("\n"),
    }];
  });
}

async function collect(env: Env, runId: string): Promise<{
  entries: Entry[];
  counts: Record<string, number>;
  records: Array<{
    source_type: string;
    source_id: string;
    title: string;
    searchable_text: string;
    record_data: Record<string, unknown>;
  }>;
}> {
  const [reports, projects, updates, polls, site, videos] = await Promise.all([
    readPublic(env, runId, "needs_with_metrics", {
      select: "id,title,description,category,state,lga,community,people_affected,urgency,suggested_solution,status,verification_score,verified_at,created_at,updated_at,support_count,challenge_count,priority_score",
      order: "updated_at.desc",
    }),
    readPublic(env, runId, "fixit_impact_projects", {
      select: "id,title,summary,state,lga,community,category,status,budget_amount,amount_raised,currency,public_partner,target_date,completed_at,created_at,updated_at",
      order: "updated_at.desc",
    }),
    readPublic(env, runId, "fixit_impact_updates", {
      select: "id,project_id,update_text,status,created_at",
      order: "created_at.desc",
    }),
    readPublic(env, runId, "voting_polls", {
      select: "id,title,description,poll_type,election_level,geographic_scope,state,lga,community,starts_at,ends_at,status,created_at,updated_at",
      status: "eq.published",
      order: "updated_at.desc",
    }),
    readPublic(env, runId, "site_content", {
      select: "id,content_key,title,body",
      published: "eq.true",
    }),
    readPublic(env, runId, "fixit_video_guides", {
      select: "id,title,description,sort_order",
      is_published: "eq.true",
      order: "sort_order.asc",
    }),
  ]);

  const reportEntries = entriesFrom(
    reports, "public-report", "report", "title", [
      ["Description", "description", 2500],
      ["Category", "category"], ["State", "state"], ["LGA", "lga"],
      ["Community", "community"], ["People affected", "people_affected"],
      ["Urgency", "urgency"], ["Suggested solution", "suggested_solution", 1200],
      ["Status", "status"], ["Verification score", "verification_score"],
      ["Verified at", "verified_at"], ["Created", "created_at"],
      ["Updated", "updated_at"], ["Support count", "support_count"],
      ["Challenge count", "challenge_count"], ["Priority score", "priority_score"],
    ],
  );

  const projectEntries = entriesFrom(
    projects, "impact-project", "project", "title", [
      ["Summary", "summary", 2500], ["State", "state"], ["LGA", "lga"],
      ["Community", "community"], ["Category", "category"],
      ["Status", "status"], ["Budget", "budget_amount"],
      ["Amount raised", "amount_raised"], ["Currency", "currency"],
      ["Public partner", "public_partner"], ["Target date", "target_date"],
      ["Completed", "completed_at"], ["Created", "created_at"],
      ["Updated", "updated_at"],
    ],
  );

  const projectTitles = new Map(
    projects.map(p => [String(p.id), field(p, "title")]),
  );

  const updateEntries: Entry[] = updates.flatMap((row, i) => {
    const update = field(row, "update_text", 2500);
    if (!update) return [];

    const title = projectTitles.get(String(row.project_id));
    return [{
      source_type: "impact-project-update",
      source_id: `project-update:${String(row.id ?? i)}`,
      title: `Project update: ${title || "Public impact project"}`,
      text: [
        `Status: ${field(row, "status")}`,
        `Update: ${update}`,
        `Published: ${field(row, "created_at")}`,
      ].filter(x => !x.endsWith(": ")).join("\n"),
    }];
  });

  const pollIds = polls.map(p => String(p.id)).filter(Boolean);
  let candidates: Row[] = [];

  if (pollIds.length) {
    candidates = await readPublic(env, runId, "voting_candidates", {
      select: "poll_id,candidate_name,party_name,ballot_number",
      poll_id: `in.(${pollIds.join(",")})`,
    });
  }

  const options = new Map<string, string[]>();
  for (const candidate of candidates) {
    const id = String(candidate.poll_id);
    const option = [
      field(candidate, "candidate_name"),
      field(candidate, "party_name"),
      field(candidate, "ballot_number"),
    ].filter(Boolean).join(" — ");

    if (option) options.set(id, [...(options.get(id) || []), option]);
  }

  const pollEntries = entriesFrom(
    polls, "published-poll", "poll", "title", [
      ["Description", "description", 2000],
      ["Poll type", "poll_type"], ["Election level", "election_level"],
      ["Geographic scope", "geographic_scope"], ["State", "state"],
      ["LGA", "lga"], ["Community", "community"],
      ["Starts", "starts_at"], ["Ends", "ends_at"], ["Status", "status"],
    ],
  ).map(entry => {
    const id = entry.source_id.slice("poll:".length);
    const choices = options.get(id) || [];
    return {
      ...entry,
      text: entry.text + (
        choices.length
          ? `\nPublished options: ${choices.join("; ")}`
          : "\nNo public poll options were returned. Individual ballots are excluded."
      ),
    };
  });

  const siteEntries = entriesFrom(
    site, "published-site-content", "site", "title", [
      ["Section key", "content_key"],
      ["Published content", "body", 9000],
    ],
  );

  const videoEntries = entriesFrom(
    videos, "published-video-guide", "video", "title", [
      ["Description", "description", 2500],
    ],
  );

  const entries = [
    ...reportEntries, ...projectEntries, ...updateEntries,
    ...pollEntries, ...siteEntries, ...videoEntries,
  ];

  // Structured public-report records make location and status queries
  // independent of vector similarity and the 1,800-character chunk limit.
  const records = reports.flatMap((row, i) => {
    const id = String(row.id ?? "");
    if (!id) return [];

    const title = field(row, "title", 240) || `Public report ${i + 1}`;
    const recordData = {
      state: field(row, "state", 120),
      lga: field(row, "lga", 160),
      community: field(row, "community", 160),
      category: field(row, "category", 120),
      status: field(row, "status", 80),
      urgency: field(row, "urgency", 80),
      created_at: field(row, "created_at", 80),
      updated_at: field(row, "updated_at", 80),
      people_affected: field(row, "people_affected", 80),
      suggested_solution: field(row, "suggested_solution", 1200),
      verification_score: field(row, "verification_score", 40),
      support_count: field(row, "support_count", 40),
      challenge_count: field(row, "challenge_count", 40),
      priority_score: field(row, "priority_score", 40),
    };

    const searchableText = [
      title,
      field(row, "description", 2500),
      ...Object.entries(recordData).map(
        ([key, value]) => `${key}: ${String(value)}`
      ),
    ].filter(Boolean).join("\n");

    return [{
      source_type: "public-report",
      source_id: `report:${id}`,
      title,
      searchable_text: searchableText,
      record_data: recordData,
    }];
  });

  console.info("Manual 2 collection completed:", JSON.stringify({
    runId,
    totalEntries: entries.length,
    pollCandidatesRead: candidates.length,
    sourceCounts: {
      reports: reportEntries.length,
      impact_projects: projectEntries.length,
      impact_updates: updateEntries.length,
      published_polls: pollEntries.length,
      published_site_sections: siteEntries.length,
      published_video_guides: videoEntries.length,
    },
  }));

  return {
    entries,
    records,
    counts: {
      reports: reportEntries.length,
      impact_projects: projectEntries.length,
      impact_updates: updateEntries.length,
      published_polls: pollEntries.length,
      published_site_sections: siteEntries.length,
      published_video_guides: videoEntries.length,
    },
  };
}

async function hash(text: string): Promise<string> {
  const bytes = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return [...new Uint8Array(bytes)]
    .map(x => x.toString(16).padStart(2, "0"))
    .join("");
}

function split(text: string): string[] {
  const paragraphs = text.split(/\n\s*\n/);
  const output: string[] = [];
  let current = "";

  for (const raw of paragraphs) {
    let part = raw.trim();
    if (!part) continue;

    while (part.length > CHUNK_SIZE) {
      if (current) output.push(current);
      current = "";
      output.push(part.slice(0, CHUNK_SIZE));
      part = part.slice(CHUNK_SIZE);
    }

    if (current.length + part.length + 2 > CHUNK_SIZE) {
      if (current) output.push(current);
      current = part;
    } else {
      current = current ? `${current}\n\n${part}` : part;
    }
  }

  if (current) output.push(current);
  return output;
}

async function embed(env: Env, texts: string[]): Promise<number[][]> {
  const result = await env.AI.run(MODEL, { text: texts }) as {
    data?: number[][];
  };

  if (
    !Array.isArray(result?.data) ||
    result.data.length !== texts.length ||
    result.data.some(v =>
      !Array.isArray(v) ||
      v.length !== DIMENSIONS ||
      v.some(n => !Number.isFinite(n))
    )
  ) {
    throw new Error("Manual 2 embedding response was invalid.");
  }

  return result.data;
}

export async function refreshManualTwo(env: Env): Promise<number> {
  if (!env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error("Manual 2 service role is not configured.");
  }

  const runId = crypto.randomUUID();
  const startedAt = new Date().toISOString();
  const refreshStarted = Date.now();

  console.info("Manual 2 refresh started:", JSON.stringify({
    runId,
    startedAt,
  }));

  const { entries, counts, records } = await collect(env, runId);

  console.info("Manual 2 entries ready for chunking:", JSON.stringify({
    runId,
    entryCount: entries.length,
    sourceCounts: counts,
  }));

  if (!entries.length) {
    console.error("Manual 2 refresh stopped: no public entries collected.", JSON.stringify({
      runId,
      sourceCounts: counts,
      previousSnapshotPreserved: true,
    }));
    throw new Error("Manual 2 returned no public content; previous snapshot retained.");
  }

  const prepared: Array<Omit<Chunk, "embedding" | "text">> = [];

  for (const entry of entries) {
    for (const [index, content] of split(entry.text).entries()) {
      const identity = `${runId}:${entry.source_type}:${entry.source_id}:${index}:${content}`;
      prepared.push({
        ...entry,
        chunk_id: await hash(identity),
        content,
        content_hash: await hash(content),
      });
    }
  }

  const chunks: Chunk[] = [];
  const totalBatches = Math.ceil(prepared.length / 8);

  for (let offset = 0; offset < prepared.length; offset += 8) {
    const batch = prepared.slice(offset, offset + 8);
    const batchNumber = Math.floor(offset / 8) + 1;

    console.info("Manual 2 embedding batch started:", JSON.stringify({
      runId,
      batch: batchNumber,
      totalBatches,
      chunksInBatch: batch.length,
      completedChunks: chunks.length,
      totalChunks: prepared.length,
    }));

    let vectors: number[][];
    try {
      vectors = await embed(
        env,
        batch.map(c => `${c.title}\n\n${c.content}`),
      );
    } catch (error) {
      console.error("Manual 2 embedding batch failed:", JSON.stringify({
        runId,
        batch: batchNumber,
        totalBatches,
        completedChunks: chunks.length,
        totalChunks: prepared.length,
        error: errorMessage(error),
      }));
      throw new Error(
        `Manual 2 embedding batch ${batchNumber}/${totalBatches} failed: ${errorMessage(error)}`,
      );
    }

    batch.forEach((item, i) => {
      chunks.push({
        ...item,
        text: item.content,
        embedding: vectors[i],
      });
    });

    console.info("Manual 2 embedding batch completed:", JSON.stringify({
      runId,
      batch: batchNumber,
      totalBatches,
      completedChunks: chunks.length,
      totalChunks: prepared.length,
    }));
  }

  const uniqueChunks = new Map<string, Chunk>();
  let duplicateChunkCount = 0;

  for (const chunk of chunks) {
    const existing = uniqueChunks.get(chunk.chunk_id);

    if (existing) {
      if (
        existing.source_type !== chunk.source_type ||
        existing.source_id !== chunk.source_id ||
        existing.content_hash !== chunk.content_hash ||
        existing.content !== chunk.content
      ) {
        throw new Error(
          `Manual 2 chunk ID collision with conflicting content: ${chunk.chunk_id}`,
        );
      }

      duplicateChunkCount++;
      continue;
    }

    uniqueChunks.set(chunk.chunk_id, chunk);
  }

  const payload = [...uniqueChunks.values()].map(c => ({
    chunk_id: c.chunk_id,
    source_type: c.source_type,
    source_id: c.source_id,
    title: c.title,
    content: c.content,
    content_hash: c.content_hash,
    embedding: c.embedding,
  }));

  console.info("Manual 2 duplicate chunk check:", JSON.stringify({
    runId,
    originalChunks: chunks.length,
    uniqueChunks: payload.length,
    duplicateChunkCount,
  }));

  console.info("Manual 2 snapshot commit started:", JSON.stringify({
    runId,
    chunkCount: payload.length,
    sourceCounts: counts,
  }));

  const response = await fetch(
    `${base(env)}/rest/v1/rpc/replace_fix_ai_manual_two_snapshot_v2`,
    {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        chunks: payload,
        records,
        source_counts: counts,
        snapshot_started_at: startedAt,
      }),
      signal: AbortSignal.timeout(120000),
    },
  );

  const responseBody = await response.text();

  if (!response.ok) {
    const body = diagnosticBody(responseBody);
    console.error("Manual 2 snapshot commit failed:", JSON.stringify({
      runId,
      status: response.status,
      response: body || "(empty response body)",
      chunkCount: payload.length,
      previousSnapshotPreserved: true,
    }));
    throw new Error(
      `Manual 2 snapshot commit failed (${response.status}): ${body || "empty response body"}`,
    );
  }

  let committedCount = 0;
  try {
    committedCount = Number(JSON.parse(responseBody)) || 0;
  } catch {
    committedCount = 0;
  }

  const finalCount = committedCount || chunks.length;

  console.info("Manual 2 snapshot commit completed:", JSON.stringify({
    runId,
    status: response.status,
    databaseResult: responseBody.slice(0, 200) || "(empty response body)",
    committedChunks: finalCount,
    sourceCounts: counts,
    durationMs: Date.now() - refreshStarted,
  }));

  return finalCount;
}

type SearchRow = {
  chunk_id: string;
  source_type: string;
  source_id: string;
  title: string;
  content: string;
  similarity: number;
  snapshot_completed_at: string;
};

export async function searchManualTwoKnowledge(
  env: Env,
  authorization: string,
  query: string,
): Promise<KnowledgeEntry[]> {
  const vectors = await embed(env, [query]);

  const response = await fetch(
    `${base(env)}/rest/v1/rpc/search_fix_ai_manual_two`,
    {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        Authorization: authorization,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        query_embedding: `[${vectors[0].join(",")}]`,
        match_count: 8,
      }),
      signal: AbortSignal.timeout(15000),
    },
  );

  if (!response.ok) throw new Error(`Manual 2 search failed (${response.status})`);

  const rows = await response.json() as SearchRow[];
  const seen = new Set<string>();
  const sourceCounts = new Map<string, number>();

  return rows
    .filter(r =>
      typeof r.content === "string" &&
      r.content.trim().length >= 40 &&
      Number.isFinite(Number(r.similarity)) &&
      Number(r.similarity) >= 0.38
    )
    .sort((a, b) => Number(b.similarity) - Number(a.similarity))
    .filter(r => {
      if (seen.has(r.chunk_id)) return false;
      const count = sourceCounts.get(r.source_id) || 0;
      if (count >= 2) return false;
      seen.add(r.chunk_id);
      sourceCounts.set(r.source_id, count + 1);
      return true;
    })
    .slice(0, 5)
    .map(r => ({
      id: `manual-two-${r.chunk_id}`,
      title: `Manual 2 public snapshot — ${r.title}`,
      text: `Snapshot completed: ${r.snapshot_completed_at || "unknown"}\nSource: ${r.source_type}\n\n${r.content}`,
      topics: ["Manual 2", "daily public snapshot", r.source_type],
      keywords: [],
      semanticScore: Number(r.similarity),
    }));
}


function extractManualTwoReportLocation(message: string): {
  filter_state: string;
  filter_lga: string;
  filter_community: string;
} {
  const text = message.trim();

  const normalize = (value: string) =>
    value.replace(/[?.!,;:]+$/g, "").replace(/\s+/g, " ").trim();

  // Explicit community, village or ward references take precedence.
  const community = text.match(
    /\b(?:in|for|within|at)\s+(?:the\s+)?([a-z][a-z\s'-]{1,50}?)\s+(?:community|village|ward)\b/i
  );

  if (community) {
    return {
      filter_state: "",
      filter_lga: "",
      filter_community: normalize(community[1]),
    };
  }

  // Explicit LGA references.
  const lga = text.match(
    /\b([a-z][a-z\s'-]{1,50}?)\s+LGA\b/i
  );

  if (lga) {
    return {
      filter_state: "",
      filter_lga: normalize(lga[1]),
      filter_community: "",
    };
  }

  // Explicit state references.
  const state = text.match(
    /\b(?:in|for|within)\s+(?:the\s+)?([a-z][a-z\s'-]{1,50}?)\s+state\b/i
  );

  if (state) {
    return {
      filter_state: normalize(state[1]),
      filter_lga: "",
      filter_community: "",
    };
  }

  // A bare place following "in", "for", "within", or "around"
  // is treated as an LGA, matching the existing Abakaliki query use.
  const place = text.match(
    /\b(?:in|from|for|within|around)\s+(?:the\s+)?([a-z][a-z\s'-]{1,50}?)(?=\s+and\s+(?:list|show|give|display|explain|tell|provide|count)\b|\s+(?:lga|state|community|ward|village)\b|[?.!,;:]|$)/i
  );

  if (place) {
    const name = normalize(place[1]);

    // Avoid interpreting generic question words as locations.
    if (!/^(?:the|number|total|how many|all|any|each)$/i.test(name)) {
      return {
        filter_state: "",
        filter_lga: name,
        filter_community: "",
      };
    }
  }

  return {
    filter_state: "",
    filter_lga: "",
    filter_community: "",
  };
}

export async function searchManualTwoReports(
  env: Env,
  message: string,
): Promise<KnowledgeEntry[]> {
  if (!env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error("Manual 2 service role is not configured.");
  }

  const response = await fetch(
    `${base(env)}/rest/v1/rpc/search_fix_ai_manual_two_reports`,
    {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: JSON.stringify({
        search_text: "",
        ...extractManualTwoReportLocation(message),
        filter_category: "",
        filter_status: "",
        filter_urgency: "",
        date_from: null,
        date_to: null,
        result_limit: 50,
        result_offset: 0,
      }),
      signal: AbortSignal.timeout(15000),
    },
  );

  if (!response.ok) {
    const detail = diagnosticBody(await response.text());
    throw new Error(
      `Manual 2 report search failed (${response.status}): ${detail}`
    );
  }

  const result = await response.json() as {
    total?: number;
    records?: Array<{
      title?: string;
      searchable_text?: string;
      record_data?: Record<string, unknown>;
    }>;
    snapshot_completed_at?: string;
  };

  const rows = Array.isArray(result.records) ? result.records : [];

  const location = extractManualTwoReportLocation(message);
  const hasLocationFilter = Boolean(
    location.filter_state || location.filter_lga || location.filter_community
  );

  const terms = message.toLowerCase().match(/[a-z0-9]{3,}/g) || [];
  const relevant = (hasLocationFilter ? rows : rows.filter(row => {
    const content =
      `${row.title || ""} ${row.searchable_text || ""}`.toLowerCase();
    return !terms.length || terms.some(term => content.includes(term));
  })).slice(0, 12);

  const locationDescription = location.filter_community
    ? `Community: ${location.filter_community}`
    : location.filter_lga
      ? `LGA: ${location.filter_lga}`
      : location.filter_state
        ? `State: ${location.filter_state}`
        : "All locations";

  return [{
    id: "manual-two-structured-public-reports",
    title: "Manual 2 structured public report records",
    text: [
      hasLocationFilter
        ? `Exact matching public report count for ${locationDescription}: ${Number(result.total || 0)}.`
        : `Exact public report total in the current snapshot: ${Number(result.total || 0)}.`,
      `Location filter: ${locationDescription}.`,
      `Snapshot completed: ${result.snapshot_completed_at || "unknown"}.`,
      `Structured records returned: ${rows.length}.`,
      ...relevant.map(row => {
        const data = row.record_data || {};
        const title = String(row.title || "Public report").trim();
        const searchableLines = String(row.searchable_text || "")
          .split("\n")
          .filter(line => {
            const value = line.trim();
            if (!value || value.toLowerCase() == title.toLowerCase()) {
              return false;
            }
            return !/^(state|lga|community|category|status|urgency|created_at|updated_at|people_affected|suggested_solution|verification_score|support_count|challenge_count|priority_score):/i.test(value);
          });

        return [
          title,
          searchableLines.join("\n"),
          `Location: ${[data.community, data.lga, data.state].filter(Boolean).join(", ")}`,
          `Category: ${String(data.category || "Not stated")}`,
          `Status: ${String(data.status || "Not stated")}`,
          `Urgency: ${String(data.urgency || "Not stated")}`,
        ].filter(Boolean).join("\n");
      }),
    ].join("\n\n"),
    topics: ["reports", "public reports", "community issues", "Manual 2"],
    keywords: ["report", "reports", "count", "total", "community", "issue", "location"],
    semanticScore: 1,
  }];
}
