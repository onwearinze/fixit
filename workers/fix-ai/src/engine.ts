export type KnowledgeEntry = {
  id: string;
  title: string;
  text: string;
  topics: string[];
  keywords: string[];
  steps?: string[];
  caution?: string;
  semanticScore?: number;
};

export type ChatTurn = { role: "user" | "assistant"; content: string };
export type EngineInput = {
  message: string;
  history?: ChatTurn[];
  personalMemory?: string;
  publicKnowledge?: KnowledgeEntry[];
};

export type Evidence = { id: string; title: string; score: number };

export type EngineResult = {
  reply: string;
  intent: string;
  evidence: Evidence[];
  confidence: number;
  needsClarification: boolean;
};

type Ranked = { entry: KnowledgeEntry; score: number };

const STOP = new Set(
  "a an and are as at be been being but by can could did do does for from had has have how i if in into is it its me my of on or our please should so than that the their them then there these they this to was we were what when where which who why will with would you your".split(" "),
);

const SYNONYMS: Record<string, string[]> = {
  account: ["accounts", "register", "registration", "signup", "sign", "signin", "login", "log"],
  locality: ["verify", "verification", "verified", "ward", "lga", "residence", "gps", "location"],
  report: ["reports", "reporting", "issue", "problem", "complaint", "infrastructure"],
  poll: ["polls", "vote", "voting", "election", "ballot", "candidate"],
  reward: ["rewards", "point", "points", "earn", "claim", "prize", "incentive"],
  referral: ["referrals", "refer", "invite", "invitation", "link", "code", "share"],
  badge: ["badges", "achievement", "achievements", "milestone"],
  privacy: ["private", "personal", "security", "data", "confidential"],
  representative: ["government", "govrep", "official", "ministry", "chairman", "commissioner"],
};

const SYNONYM_INDEX = new Map<string, string>();
for (const [canonical, terms] of Object.entries(SYNONYMS)) {
  SYNONYM_INDEX.set(canonical, canonical);
  for (const term of terms) SYNONYM_INDEX.set(term, canonical);
}

function normalize(value: string): string {
  return String(value || "").toLowerCase().normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
}

function tokens(value: string): string[] {
  return normalize(value).split(" ").filter(t => t.length > 1 && !STOP.has(t));
}

function canonical(term: string): string {
  return SYNONYM_INDEX.get(term) || term;
}

function unique(values: string[]): string[] {
  return [...new Set(values)];
}

function expand(values: string[]): string[] {
  return unique(values.flatMap(v => [v, canonical(v)]));
}

function overlap(a: string[], b: string[]): number {
  if (!a.length || !b.length) return 0;
  const right = new Set(b);
  return a.filter(x => right.has(x)).length / Math.sqrt(a.length * b.length);
}

function scoreEntry(query: string, entry: KnowledgeEntry): number {
  const q = expand(tokens(query));
  const title = expand(tokens(entry.title));
  const keys = expand(entry.keywords.flatMap(tokens));
  const topics = expand(entry.topics.flatMap(tokens));
  const body = expand(tokens(entry.text));

  let score = 0;
  for (const term of q) {
    if (title.includes(term)) score += 5;
    if (keys.includes(term)) score += 3;
    if (topics.includes(term)) score += 2;
    if (body.includes(term)) score += 0.8;
  }

  score *= 0.75 + Math.min(0.5, overlap(q, [...title, ...keys, ...topics]));
  score /= Math.max(1, Math.sqrt(q.length));

  // Vector similarity is an independent relevance signal, not a keyword.
  if (Number.isFinite(entry.semanticScore)) {
    score += Math.max(0, Math.min(1, entry.semanticScore!)) * 1.5;
  }

  return score;
}

function isGreeting(message: string): boolean {
  return /^(hi|hello|hey|good morning|good afternoon|good evening)\b/i.test(normalize(message));
}

function isSecurityQuestion(message: string): boolean {
  return /\b(password|one time password|otp|recovery code|secret key|access token|withdrawal pin)\b/i.test(message);
}

function isPrivateAccountQuery(message: string): boolean {
  return /\b(my account|my balance|my points|my report|my vote|my profile|my referral|my locality status)\b/i.test(message);
}

function isFixItQuestion(message: string): boolean {
  return /\b(fixit|fix it|fixit 9ja|locality verification|verified locality|referral points|fixit points|fix ai)\b/i.test(message);
}

function asksForCurrentInformation(message: string): boolean {
  return /\b(?:today|tonight|currently|current|latest|recent|breaking|this week|this month|right now|news|headlines?|current affairs|public reaction|what happened|what is happening|what's happening|people saying|public opinion|trending|viral|social media|Nigeria|Nigerian|Naija|Tinubu|Shettima|president|presidency|governor|senator|minister|ministry|government|assembly|election|politics|policy|legislation|protest|strike|security|insecurity|kidnapping|bandit|banditry|terrorism|violence|crime|court|judgment|judgement|economy|inflation|prices|cost of living|fuel|petrol|diesel|naira|exchange rate|business|trade|tax|budget|revenue|employment|jobs|education|school|university|admission|health|hospital|epidemic|electricity|power supply|blackout|outage|water|road|highway|bridge|transport|rail|airport|flood|weather|disaster|environment|community|infrastructure|public service|local government|state government|federal government|accountability|corruption|development|project)\b/i.test(message);
}

function classify(message: string): string {
  const s = normalize(message);

  if (isGreeting(s)) return "greeting";
  if (isSecurityQuestion(s)) return "security-warning";
  if (isPrivateAccountQuery(s)) return "private-account-query";
  if (/\b(privacy|privacy policy|personal data|data protection|delete my data|erase my data)\b/.test(s)) return "privacy";

  if (/\b(compare|comparison|difference|versus|vs)\b/.test(s)) return "comparison";
  if (/\b(eligible|eligibility|qualify|qualification|can i|am i allowed)\b/.test(s)) return "eligibility";
  if (/\b(steps|step by step|how do i|how can i|how to|process|where do i|show me)\b/.test(s)) return "procedure";
  if (/\b(why|reason|cause|because|explain|meaning|describe)\b/.test(s)) return "explanation";

  if (isFixItQuestion(message)) return "fixit";
  if (asksForCurrentInformation(message)) return "current-affairs";

  return "general-knowledge";
}

export function resolveFollowUp(message: string, history: ChatTurn[]): string {
  const q = normalize(message);

  // Detect follow-ups referring to previously retrieved public reports.
  const isReportReference =
    /\b(?:which of them|which ones|which one|their titles|list them|those reports|these reports|are any of them|which are)\b/.test(q);

  const isFollowUp =
    /^(and|also|what about|how about|then|why|where|when|that|it|those|these|can you expand|tell me more|no|incorrect|not correct|check again|try again|look again|recheck)\b/.test(q) ||
    isReportReference;

  if (!isFollowUp) return message;

  // A report-reference follow-up must reconnect to the original
  // report query, not an intervening request for titles or formatting.
  const previous = [...history].reverse().find(turn =>
    turn.role === "user" &&
    turn.content.trim() &&
    (
      !isReportReference ||
      /\b(?:report|reports|reported issue|reported need)\b/i.test(turn.content)
    )
  );

  return previous
    ? `${previous.content}. Follow-up question: ${message}`
    : message;
}
function greeting(): EngineResult {
  return {
    reply: "Hello. I’m Fix, the FixIt 9ja assistant. I can explain FixIt features, civic participation, locality verification, reporting, polls, rewards and referrals. I can also help with general questions.",
    intent: "greeting",
    evidence: [],
    confidence: 1,
    needsClarification: false,
  };
}

export function answerFixIt(input: EngineInput): EngineResult {
  const message = String(input.message || "").trim().slice(0, 4000);
  const history = (Array.isArray(input.history) ? input.history : [])
    .slice(-12)
    .filter(t => t && (t.role === "user" || t.role === "assistant") && typeof t.content === "string");

  if (!message) {
    return {
      reply: "Please enter a question.",
      intent: "empty",
      evidence: [],
      confidence: 1,
      needsClarification: true,
    };
  }

  if (isGreeting(message)) return greeting();

  if (isSecurityQuestion(message)) {
    return {
      reply: "For your security, never share a password, OTP, recovery code, withdrawal PIN, secret key or authentication token with Fix or anyone else. Use FixIt’s official sign-in and account-recovery process.",
      intent: "security-warning",
      evidence: [],
      confidence: 1,
      needsClarification: false,
    };
  }

  if (isPrivateAccountQuery(message)) {
    return {
      reply: "I can explain how that FixIt feature works, but I cannot verify your personal balance, votes, reports, referral status or profile from this knowledge service. Please check the relevant signed-in section of FixIt, where your account permissions apply.",
      intent: "private-account-query",
      evidence: [],
      confidence: 0.99,
      needsClarification: false,
    };
  }

  const contextual = resolveFollowUp(message, history);
  const intent = classify(contextual);
  const corpus = Array.isArray(input.publicKnowledge) ? input.publicKnowledge : [];

  const ranked: Ranked[] = corpus
    .map(entry => ({ entry, score: scoreEntry(contextual, entry) }))
    .filter(item => {
      if (item.entry.semanticScore !== undefined) {
        return Number.isFinite(item.entry.semanticScore) &&
          item.entry.semanticScore >= 0.38;
      }
      return item.score >= 0.45;
    });

  // Keep vector-search results in their actual similarity order.
  // Do not let keyword scores reshuffle semantically ranked chunks.
  const semanticRanked = ranked
    .filter(item => item.entry.semanticScore !== undefined)
    .sort((a, b) =>
      Number(b.entry.semanticScore) - Number(a.entry.semanticScore)
    );

  const lexicalRanked = ranked
    .filter(item => item.entry.semanticScore === undefined)
    .sort((a, b) => b.score - a.score);

  const orderedRanked = intent === "current-affairs"
    ? [...lexicalRanked, ...semanticRanked]
    : [...semanticRanked, ...lexicalRanked];

  // Procedural FixIt instructions must come from the authoritative manual.
  const procedureEvidence = intent === "procedure"
    ? orderedRanked.filter(item =>
        item.entry.id.startsWith("authoritative-manual-") ||
        item.entry.topics.some(topic =>
          /authoritative manual/i.test(topic)
        ) ||
        item.entry.topics.some(topic =>
          topic.toLowerCase() === "manual"
        )
      )
    : orderedRanked;

  let useful: Ranked[];

  if (intent === "current-affairs") {
    const selected: Ranked[] = [];
    const add = (item: Ranked | undefined) => {
      if (item && !selected.some(existing => existing.entry.id === item.entry.id)) {
        selected.push(item);
      }
    };

    // Reserve evidence slots for relevant reporting and public discussion.
    add(procedureEvidence.find(item =>
      /^(rss|news)-/i.test(item.entry.id) ||
      /\b(news|reporting|headline)\b/i.test(item.entry.topics.join(" "))
    ));

    for (const platform of ["youtube", "tiktok", "reddit"]) {
      add(procedureEvidence.find(item =>
        item.entry.id.startsWith(`social-${platform}-`)
      ));
    }

    // Fill remaining slots by the engine's existing relevance order.
    for (const item of procedureEvidence) {
      if (selected.length >= 5) break;
      add(item);
    }

    useful = selected.slice(0, 5);
  } else {
    useful = procedureEvidence.slice(0, 5);
  }

  const evidence = useful.map(item => ({
    id: item.entry.id,
    title: item.entry.title,
    score: Number(item.score.toFixed(3)),
  }));

  // General and current-affairs questions are not blocked by a lack
  // of FixIt manual matches. The language model handles those separately.
  if (intent === "general-knowledge" || intent === "current-affairs") {
    return {
      reply: "",
      intent,
      evidence,
      confidence: 0.5,
      needsClarification: false,
    };
  }

  if (intent === "fixit" || intent === "procedure" || intent === "eligibility" ||
      intent === "comparison" || intent === "explanation") {
    if (
      !useful.length ||
      (
        useful[0].score < 0.45 &&
        !(Number.isFinite(useful[0].entry.semanticScore) &&
          useful[0].entry.semanticScore! >= 0.48)
      )
    ) {
      return {
        reply: "I couldn't locate sufficiently relevant published FixIt guidance for that question. Could you clarify which FixIt feature you mean? I won't guess at platform rules, eligibility, rewards or account status.",
        intent,
        evidence: [],
        confidence: 0.2,
        needsClarification: true,
      };
    }
  }

  // The Worker generates the natural-language answer.
  // Never expose an internal retrieval-status message to the user.
  const reply = "";

  return {
    reply,
    intent,
    evidence,
    confidence: useful.length ? 0.7 : 0.35,
    needsClarification: false,
  };
}
