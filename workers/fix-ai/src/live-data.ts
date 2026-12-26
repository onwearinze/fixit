type Env = {
  SUPABASE_URL: string;
  SUPABASE_ANON_KEY: string;
};

type Row = Record<string, unknown>;

export type LiveDataResult = {
  status: "not_requested" | "available" | "unavailable";
  text?: string;
  updatedAt?: string;
};

const STOP = new Set((
  "a an and are as at be been but by can could did do does for from had has have how i in is it its me my of on or our please should so that the their them then there these they this to was we were what when where which who why will with would you your fix fixit the latest current recent today now happening show tell me about public reports report need needs community communities issue issues project projects impact intervention interventions funding milestone milestones progress poll polls voting vote votes election elections candidate candidates option options open active ongoing closed resolved status right currently trending updates"
).split(" "));

const OPEN_REPORTS = new Set([
  "submitted",
  "under_review",
  "verified",
  "verified_qualified",
]);

function normal(value: unknown): string {
  return String(value ?? "")
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function str(value: unknown): string {
  return String(value ?? "").trim();
}

function topicsFor(message: string): string[] {
  const q = normal(message);

  const reports =
    /\b(report|reports|reported issue|reported issues|community issue|community issues|need|needs|problem|problems|concern|concerns|flood|road|water|electricity|health|school)\b/.test(q);

  const impact =
    /\b(impact project|impact projects|project|projects|intervention|interventions|funding|funded|milestone|milestones|progress|budget)\b/.test(q);

  const polls =
    /\b(poll|polls|vote|voting|election|elections|candidate|candidates|ballot)\b/.test(q);

  const selected: string[] = [];

  if (reports) selected.push("reports");
  if (impact) selected.push("impact");
  if (polls) selected.push("polls");

  return selected;
}

function locationPhrase(message: string): string {
  const match = message.match(/\b(?:in|around|within|near)\s+([a-z][a-z\s'-]{1,55})/i);
  if (!match) return "";

  let phrase = normal(match[1]);
  phrase = phrase.replace(
    /\b(right now|currently|today|latest|recent|open|active|ongoing|reports|projects|polls|please|show me|tell me)\b.*$/,
    "",
  ).trim();

  if (!phrase || /^(my area|my locality|my community|the community|nigeria)$/.test(phrase)) {
    return "";
  }
  return phrase;
}

function matchesLocation(row: Row, location: string): boolean {
  if (!location) return true;
  const place = normal([row.state, row.lga, row.community].map(str).join(" "));
  return place.includes(location) ||
    location.split(" ").filter(Boolean).every(word => place.includes(word));
}

function searchTerms(message: string, location: string): string[] {
  const locationWords = new Set(location.split(" ").filter(Boolean));
  return normal(message).split(" ").filter(word =>
    word.length > 2 && !STOP.has(word) && !locationWords.has(word)
  );
}

function matchesTerms(row: Row, terms: string[]): boolean {
  if (!terms.length) return true;
  const text = normal([
    row.title, row.description, row.summary, row.category,
    row.state, row.lga, row.community,
  ].map(str).join(" "));
  return terms.some(term => text.includes(term));
}

function asksForReportCount(message: string): boolean {
  const q = normal(message);

  const mentionsReports =
    /\b(report|reports|reported issues|community reports)\b/.test(q);

  const asksForCount =
    /\b(how many|number of|total number|count of|count|quantity of)\b/.test(q);

  return mentionsReports && asksForCount;
}

async function readExactReportCount(env: Env): Promise<number> {
  const url = new URL(
    `${env.SUPABASE_URL.replace(/\/$/, "")}/rest/v1/needs_with_metrics`,
  );

  url.searchParams.set("select", "id");
  url.searchParams.set("limit", "1");

  const response = await fetch(url.toString(), {
    method: "GET",
    headers: {
      apikey: env.SUPABASE_ANON_KEY,
      Accept: "application/json",
      Prefer: "count=exact",
      Range: "0-0",
    },
  });

  if (!response.ok) {
    throw new Error(
      `Exact public report count query failed (${response.status}).`,
    );
  }

  const contentRange = response.headers.get("Content-Range") || "";
  const match = contentRange.match(/\/(\d+)$/);

  if (!match) {
    throw new Error("Supabase did not return an exact report count.");
  }

  const count = Number(match[1]);

  if (!Number.isSafeInteger(count) || count < 0) {
    throw new Error("Supabase returned an invalid report count.");
  }

  return count;
}

async function readRows(
  env: Env,
  table: string,
  params: Record<string, string>,
): Promise<Row[]> {
  const url = new URL(
    `${env.SUPABASE_URL.replace(/\/$/, "")}/rest/v1/${table}`,
  );

  for (const [key, value] of Object.entries(params)) {
    url.searchParams.set(key, value);
  }

  const response = await fetch(url.toString(), {
    headers: {
      apikey: env.SUPABASE_ANON_KEY,
      Accept: "application/json",
    },
  });

  if (!response.ok) {
    throw new Error(`Public ${table} query failed (${response.status}).`);
  }

  const data: unknown = await response.json();
  return Array.isArray(data) ? data as Row[] : [];
}

function reportText(rows: Row[], message: string, location: string): string {
  let selected = rows.filter(row => matchesLocation(row, location));

  const terms = searchTerms(message, location);
  selected = selected.filter(row => matchesTerms(row, terms));

  const q = normal(message);
  if (/\b(open|unresolved|active|ongoing)\b/.test(q)) {
    selected = selected.filter(row => OPEN_REPORTS.has(str(row.status)));
  } else if (/\b(resolved|completed|closed)\b/.test(q)) {
    selected = selected.filter(row =>
      ["resolved", "archived"].includes(str(row.status))
    );
  }

  selected = selected.slice(0, 12);

  if (!selected.length) {
    return "PUBLIC REPORTS\nNo matching public reports were found in the records returned by FixIt.";
  }

  const lines = selected.map(row => {
    const place = [row.community, row.lga, row.state].map(str).filter(Boolean).join(", ");
    return [
      `• ${str(row.title)}`,
      `Status: ${str(row.status).replace(/_/g, " ")}`,
      `Category: ${str(row.category)}`,
      `Location: ${place || "Not specified"}`,
      `People affected (reported estimate): ${str(row.people_affected) || "Not stated"}`,
      `Urgency: ${str(row.urgency) || "Not stated"}`,
      `Community support: ${str(row.support_count) || "0"}`,
      `Challenges: ${str(row.challenge_count) || "0"}`,
      `Created: ${str(row.created_at)}`,
      `Description: ${str(row.description).slice(0, 650)}`,
    ].join(" | ");
  });

  return `PUBLIC COMMUNITY REPORTS (${selected.length} shown)\n${lines.join("\n")}`;
}

async function loadReports(
  env: Env,
  message: string,
  location: string,
): Promise<string> {
  if (asksForReportCount(message)) {
    const count = await readExactReportCount(env);

    return [
      "EXACT PUBLIC REPORT COUNT",
      `Total public FixIt reports: ${count}`,
      "This is the exact count returned by the needs_with_metrics database view at retrieval time, subject to the public-access policies applied by Supabase.",
      `Retrieved at: ${new Date().toISOString()}`,
      "Counting method: database exact count. No report-title keyword matching or 100-row display limit was used.",
    ].join("\n");
  }

  const rows = await readRows(env, "needs_with_metrics", {
    select: "id,title,description,category,state,lga,community,people_affected,urgency,suggested_solution,status,verification_score,verified_at,created_at,updated_at,support_count,challenge_count,priority_score",
    order: "created_at.desc",
    limit: "100",
  });

  return reportText(rows, message, location);
}

async function loadImpact(
  env: Env,
  message: string,
  location: string,
): Promise<string> {
  const [projects, milestones, relatedReports] = await Promise.all([
    readRows(env, "fixit_impact_projects", {
      select: "id,title,summary,state,lga,community,category,status,budget_amount,amount_raised,currency,public_partner,target_date,completed_at,created_at,updated_at",
      order: "created_at.desc",
      limit: "60",
    }),
    readRows(env, "need_milestones", {
      select: "id,need_id,title,description,status,target_date,completed_at,created_at,updated_at",
      order: "created_at.desc",
      limit: "100",
    }),
    readRows(env, "needs_with_metrics", {
      select: "id,state,lga,community",
      order: "created_at.desc",
      limit: "100",
    }),
  ]);

  const terms = searchTerms(message, location);
  const selectedProjects = projects
    .filter(row => matchesLocation(row, location) && matchesTerms(row, terms))
    .slice(0, 12);

  const relatedNeedIds = new Set(
    relatedReports
      .filter(row => matchesLocation(row, location))
      .map(row => str(row.id))
      .filter(Boolean),
  );

  const selectedMilestones = milestones
    .filter(row =>
      relatedNeedIds.has(str(row.need_id)) &&
      matchesTerms(row, terms)
    )
    .slice(0, 15);

  const projectIds = selectedProjects.map(row => str(row.id)).filter(Boolean);
  const milestoneIds = selectedMilestones.map(row => str(row.id)).filter(Boolean);

  const [projectUpdates, milestoneUpdates] = await Promise.all([
    projectIds.length
      ? readRows(env, "fixit_impact_updates", {
          select: "project_id,update_text,status,created_at",
          project_id: `in.(${projectIds.join(",")})`,
          order: "created_at.desc",
          limit: "60",
        })
      : Promise.resolve([]),
    milestoneIds.length
      ? readRows(env, "need_milestone_updates", {
          select: "milestone_id,update_text,created_at",
          milestone_id: `in.(${milestoneIds.join(",")})`,
          order: "created_at.desc",
          limit: "60",
        })
      : Promise.resolve([]),
  ]);

  const lines: string[] = ["PUBLIC IMPACT PROJECTS AND MILESTONES"];

  for (const row of selectedProjects) {
    const id = str(row.id);
    const updates = projectUpdates
      .filter(update => str(update.project_id) === id)
      .slice(0, 3);

    lines.push([
      `• ${str(row.title)}`,
      `Summary: ${str(row.summary).slice(0, 700)}`,
      `Location: ${[row.community, row.lga, row.state].map(str).filter(Boolean).join(", ")}`,
      `Category: ${str(row.category)}`,
      `Status: ${str(row.status).replace(/_/g, " ")}`,
      `Budget: ${str(row.currency)} ${str(row.budget_amount) || "Not published"}`,
      `Funds raised (published): ${str(row.currency)} ${str(row.amount_raised) || "0"}`,
      `Public partner: ${str(row.public_partner) || "Not stated"}`,
      `Target date: ${str(row.target_date) || "Not stated"}`,
      `Recent updates: ${updates.map(x => `${str(x.created_at)} — ${str(x.update_text)}`).join(" ; ") || "None recorded"}`,
    ].join(" | "));
  }

  for (const row of selectedMilestones) {
    const id = str(row.id);
    const updates = milestoneUpdates
      .filter(update => str(update.milestone_id) === id)
      .slice(0, 3);

    lines.push([
      `• Report milestone: ${str(row.title)}`,
      `Description: ${str(row.description).slice(0, 500)}`,
      `Status: ${str(row.status).replace(/_/g, " ")}`,
      `Target date: ${str(row.target_date) || "Not stated"}`,
      `Completed: ${str(row.completed_at) || "Not recorded"}`,
      `Recent updates: ${updates.map(x => `${str(x.created_at)} — ${str(x.update_text)}`).join(" ; ") || "None recorded"}`,
    ].join(" | "));
  }

  if (!selectedProjects.length && !selectedMilestones.length) {
    lines.push("No matching public projects or milestones were found in the records returned by FixIt.");
  }

  return lines.join("\n");
}

async function loadPolls(
  env: Env,
  message: string,
  location: string,
): Promise<string> {
  const polls = await readRows(env, "voting_polls", {
    select: "id,title,description,poll_type,election_level,geographic_scope,state,lga,community,starts_at,ends_at,status,created_at,updated_at",
    status: "eq.published",
    order: "created_at.desc",
    limit: "40",
  });

  const terms = searchTerms(message, location);
  const selected = polls
    .filter(row => matchesLocation(row, location) && matchesTerms(row, terms))
    .slice(0, 15);

  const ids = selected.map(row => str(row.id)).filter(Boolean);
  const candidates = ids.length
    ? await readRows(env, "voting_candidates", {
        select: "poll_id,candidate_name,party_name,ballot_number",
        poll_id: `in.(${ids.join(",")})`,
        order: "ballot_number.asc",
        limit: "150",
      })
    : [];

  const now = Date.now();
  const lines = ["PUBLISHED FIXIT POLLS AND VOTING ACTIVITIES"];

  for (const poll of selected) {
    const start = Date.parse(str(poll.starts_at));
    const end = Date.parse(str(poll.ends_at));
    const phase = now < start ? "upcoming" : now < end ? "open" : "closed";
    const options = candidates
      .filter(candidate => str(candidate.poll_id) === str(poll.id))
      .map(candidate => `${str(candidate.ballot_number)}. ${str(candidate.candidate_name)}${str(candidate.party_name) ? ` (${str(candidate.party_name)})` : ""}`);

    lines.push([
      `• ${str(poll.title)}`,
      `Description: ${str(poll.description).slice(0, 600)}`,
      `Type: ${str(poll.poll_type)}${str(poll.election_level) ? ` / ${str(poll.election_level)}` : ""}`,
      `Geographic scope: ${str(poll.geographic_scope)} — ${[poll.community, poll.lga, poll.state].map(str).filter(Boolean).join(", ") || "National"}`,
      `Voting phase: ${phase}`,
      `Opens: ${str(poll.starts_at)}`,
      `Closes: ${str(poll.ends_at)}`,
      `Published options: ${options.join("; ") || "No public options returned"}`,
    ].join(" | "));
  }

  if (!selected.length) {
    lines.push("No matching published polls were found in the records returned by FixIt.");
  }

  lines.push("Privacy boundary: this information contains published poll details and options only. Individual ballots and participant-only results are not accessed.");
  return lines.join("\n");
}

export async function loadLiveContext(
  env: Env,
  message: string,
  skipReports = false,
): Promise<LiveDataResult> {
  const topics = topicsFor(message).filter(
    topic => !(skipReports && topic === "reports")
  );
  if (!topics.length) return { status: "not_requested" };

  if (!env.SUPABASE_URL || !env.SUPABASE_ANON_KEY) {
    return { status: "unavailable" };
  }

  const location = locationPhrase(message);
  const updatedAt = new Date().toISOString();

  try {
    const sections = await Promise.all(topics.map(async topic => {
      if (topic === "reports") return loadReports(env, message, location);
      if (topic === "impact") return loadImpact(env, message, location);
      return loadPolls(env, message, location);
    }));

    return {
      status: "available",
      updatedAt,
      text: [
        `LIVE FIXIT PUBLIC DATA — retrieved ${updatedAt}`,
        location ? `Requested location: ${location}` : "Location filter: none specified",
        ...sections,
        "Source note: these are current public records returned by FixIt's Supabase public-access policies. Published financial figures and report descriptions are platform records, not independent audits.",
      ].join("\n\n"),
    };
  } catch {
    return { status: "unavailable" };
  }
}
