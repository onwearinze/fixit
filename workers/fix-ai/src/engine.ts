import { KNOWLEDGE, type KnowledgeEntry } from "./knowledge";

export type ChatTurn = { role: "user" | "assistant"; content: string };
export type EngineInput = { message: string; history?: ChatTurn[]; personalMemory?: string; publicKnowledge?: KnowledgeEntry[]; liveContext?: string };
export type Evidence = { id: string; title: string; score: number };
export type EngineResult = { reply: string; intent: string; evidence: Evidence[]; confidence: number; needsClarification: boolean };

type Ranked = { entry: KnowledgeEntry; score: number; matched: string[] };
const STOP = new Set(("a an and are as at be been being but by can could did do does for from had has have how i if in into is it its me my of on or our please should so than that the their them then there these they this to was we were what when where which who why will with would you your fix fixit tell explain about help want need show give" ).split(" "));
const SYNONYMS: Record<string, string[]> = {
  account: ["accounts", "register", "registration", "signup", "sign", "signin", "login", "log"],
  locality: ["verify", "verification", "verified", "ward", "lga", "residence", "gps", "location"],
  report: ["reports", "reporting", "issue", "problem", "complaint", "infrastructure"],
  poll: ["polls", "vote", "voting", "election", "ballot", "candidate"],
  reward: ["rewards", "point", "points", "earn", "claim", "prize", "incentive"],
  referral: ["referrals", "refer", "invite", "invitation", "link", "code", "share"],
  badge: ["badges", "achievement", "achievements", "milestone"],
  privacy: ["private", "personal", "security", "data", "confidential"],
  representative: ["government", "govrep", "official", "ministry", "chairman", "commissioner"]
};
const SYNONYM_INDEX = new Map<string, string>();
for (const [canonical, terms] of Object.entries(SYNONYMS)) {
  SYNONYM_INDEX.set(canonical, canonical);
  for (const term of terms) SYNONYM_INDEX.set(term, canonical);
}

function normalize(value: string): string {
  return String(value || "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
}
function tokens(value: string): string[] {
  return normalize(value).split(" ").filter(t => t.length > 1 && !STOP.has(t));
}
function canonical(term: string): string { return SYNONYM_INDEX.get(term) || term; }
function unique(values: string[]): string[] { return [...new Set(values)]; }
function expand(values: string[]): string[] { return unique(values.flatMap(v => [v, canonical(v)])); }
function overlap(a: string[], b: string[]): number {
  if (!a.length || !b.length) return 0;
  const right = new Set(b);
  return a.filter(x => right.has(x)).length / Math.sqrt(a.length * b.length);
}
function editDistance(a: string, b: string): number {
  if (Math.abs(a.length - b.length) > 2) return 99;
  const row = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    let prev = row[0]; row[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const old = row[j];
      row[j] = Math.min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] === b[j - 1] ? 0 : 1));
      prev = old;
    }
  }
  return row[b.length];
}
function fuzzyMatch(term: string, candidates: string[]): boolean {
  if (term.length < 5) return false;
  return candidates.some(candidate => candidate.length >= 5 && editDistance(term, candidate) === 1);
}
function scoreEntry(query: string, entry: KnowledgeEntry, allEntries: KnowledgeEntry[]): Ranked {
  const q = expand(tokens(query));
  const title = expand(tokens(entry.title));
  const keys = expand(entry.keywords.flatMap(tokens));
  const topics = expand(entry.topics.flatMap(tokens));
  const body = expand(tokens(entry.text));
  const qSet = new Set(q);
  const matched = q.filter(t => title.includes(t) || keys.includes(t) || topics.includes(t) || body.includes(t));
  const documentFrequency = (term: string) => allEntries.filter(e => {
    const corpus = expand([...tokens(e.title), ...tokens(e.text), ...e.keywords.flatMap(tokens), ...e.topics.flatMap(tokens)]);
    return corpus.includes(term);
  }).length;
  let score = 0;
  for (const term of qSet) {
    const idf = Math.log(1 + (allEntries.length + 1) / (1 + documentFrequency(term)));
    if (title.includes(term)) score += 5.5 * idf;
    if (keys.includes(term)) score += 3.4 * idf;
    if (topics.includes(term)) score += 2.8 * idf;
    if (body.includes(term)) score += 1.15 * idf;
    if (fuzzyMatch(term, [...title, ...keys])) score += 1.1 * idf;
  }
  const phrase = normalize(query);
  if (phrase.length > 4 && normalize(entry.title).includes(phrase)) score += 8;
  if (phrase.length > 8 && normalize(entry.text).includes(phrase)) score += 2;
  const coverage = overlap(q, [...title, ...keys, ...topics]);
  score *= 0.75 + Math.min(0.5, coverage);
  return { entry, score: score / Math.max(1, Math.sqrt(q.length)), matched: unique(matched) };
}
function classify(message: string, hits: Ranked[]): string {
  const s = normalize(message);
  if (/^(hi|hello|hey|good morning|good afternoon|good evening)\b/.test(s)) return "greeting";
  if (/\b(compare|comparison|difference|versus|vs)\b/.test(s)) return "comparison";
  if (/\b(why|reason|cause|because)\b/.test(s)) return "explanation";
  if (/\b(eligible|eligibility|qualify|qualification|can i|am i allowed)\b/.test(s)) return "eligibility";
  if (/\b(steps|step by step|how do i|how can i|how to|process|where do i|show me)\b/.test(s)) return "procedure";
  if (/\b(delete|erase|forget|privacy|memory|history)\b/.test(s)) return "privacy";
  if (/\b(my account|my balance|my points|my report|my vote|my profile|my referral)\b/.test(s)) return "private-account-query";
  if (/\b(what is|what are|explain|meaning|describe)\b/.test(s)) return "explanation";
  return hits[0]?.entry.topics[0] || "general";
}
function resolveFollowUp(message: string, history: ChatTurn[]): string {
  const q = normalize(message);
  const isFollowUp = /^(and|also|what about|how about|then|why|where|when|that|it|those|these|can you expand|tell me more)\b/.test(q);
  if (!isFollowUp) return message;
  const previous = [...history].reverse().find(turn => turn.role === "user" && turn.content.trim());
  return previous ? `${previous.content}. Follow-up question: ${message}` : message;
}
function compose(message: string, intent: string, ranked: Ranked[], memory: string): EngineResult {
  if (intent === "greeting") return { reply: "Hello. I’m Fix, the FixIt 9ja assistant. I can help explain platform features, reporting, locality verification, polls, rewards, referrals, government representatives and privacy. What would you like to work through?", intent, evidence: [], confidence: 1, needsClarification: false };
  if (intent === "private-account-query") return { reply: "I can explain how that FixIt feature works, but I cannot verify your personal balance, votes, reports, referral status or profile from this knowledge service. Please check the relevant signed-in section of FixIt, where your account permissions apply.", intent, evidence: [], confidence: 0.99, needsClarification: false };
  if (/\b(password|one time password|otp|recovery code|secret key|access token|withdrawal pin)\b/i.test(message)) return { reply: "For your security, never share a password, OTP, recovery code, withdrawal PIN, secret key or authentication token with Fix or anyone else. Use FixIt’s official sign-in and account-recovery process.", intent: "security-warning", evidence: [ { id: "privacy", title: "Privacy and personal information", score: 1 } ], confidence: 1, needsClarification: false };
  const useful = ranked.filter(x => x.score > 0.35).slice(0, 4);
  if (!useful.length || useful[0].score < 0.55) return { reply: "I can’t find enough verified FixIt guidance to answer that reliably. Could you identify the feature or section you mean? I won’t guess at current rules, eligibility, point values or account status.", intent, evidence: [], confidence: 0.18, needsClarification: true };
  const best = useful[0];
  const distinct = useful.filter(x => x.score >= best.score * 0.42);
  const steps = best.entry.steps || [];
  const heading = intent === "procedure" ? "Here is the relevant FixIt process:" : intent === "eligibility" ? "Here is what the published FixIt guidance establishes:" : intent === "comparison" ? "The relevant FixIt guidance covers these points:" : intent === "explanation" ? "Here is the explanation:" : "Here is the relevant FixIt guidance:";
  const sections = distinct.map(x => `${x.entry.title}\n${x.entry.text}`).join("\n\n");
  const stepText = steps.length ? `\n\nSuggested steps:\n${steps.map((step, i) => `${i + 1}. ${step}`).join("\n")}` : "";
  const caution = distinct.map(x => x.entry.caution).filter(Boolean).map(x => `Important: ${x}`).join("\n");
  const caveat = distinct.some(x => x.entry.id === "support") ? "" : "\n\nFor live feature availability, changing rules, exact point values or personal account status, check the current FixIt interface. This assistant does not independently inspect your account.";
  const memoryNote = memory.trim() ? "\n\nYour saved private note may help tailor explanations, but it does not change FixIt’s published rules or establish account eligibility." : "";
  const confidence = Math.max(0.2, Math.min(0.96, 0.38 + best.score / 15 + Math.min(0.12, distinct.length * 0.025)));
  return { reply: `${heading}\n\n${sections}${stepText}${caution ? `\n\n${caution}` : ""}${caveat}${memoryNote}`, intent, evidence: distinct.map(x => ({ id: x.entry.id, title: x.entry.title, score: Number(x.score.toFixed(3)) })), confidence, needsClarification: false };
}

export function answerFixIt(input: EngineInput): EngineResult {
  const message = String(input.message || "").trim().slice(0, 4000);
  const history = (Array.isArray(input.history) ? input.history : []).slice(-12).filter(t => t && (t.role === "user" || t.role === "assistant") && typeof t.content === "string");
  if (!message) return { reply: "Please enter a question about FixIt.", intent: "empty", evidence: [], confidence: 1, needsClarification: true };
  if (input.liveContext?.trim()) {
    return {
      reply: input.liveContext,
      intent: "live-public-data",
      evidence: [{ id: "live-fixit-public-data", title: "Live public FixIt records", score: 1 }],
      confidence: 0.98,
      needsClarification: false,
    };
  }

  const contextual = resolveFollowUp(message, history);
  const corpus = [...KNOWLEDGE, ...(Array.isArray(input.publicKnowledge) ? input.publicKnowledge : [])].slice(0, 80);
  const ranked = corpus.map(entry => scoreEntry(contextual, entry, corpus)).filter(x => x.score > 0).sort((a, b) => b.score - a.score);
  const intent = classify(message, ranked);
  return compose(message, intent, ranked, String(input.personalMemory || "").slice(0, 2000));
}
