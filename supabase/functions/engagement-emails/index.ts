import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CRON_SECRET = Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET");
const RESEND_KEY = Deno.env.get("RESEND_API_KEY");
const FROM = "FixIt 9ja <noreply@fixit9ja.org>";
const SITE = "https://fixit9ja.org";
const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { "content-type": "application/json" },
});
const esc = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
const day = 24 * 60 * 60 * 1000;

async function signature(userId: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(SERVICE_KEY), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode("fixit-engagement-unsubscribe:" + userId));
  return btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}
async function validSignature(userId: string, value: string) { return value === await signature(userId); }

async function sendEmail(userId: string, email: string, type: string, subject: string, html: string, metadata: Record<string, unknown> = {}) {
  if (!RESEND_KEY) throw new Error("RESEND_API_KEY is missing from Edge Function secrets.");
  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: "Bearer " + RESEND_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ from: FROM, to: [email], subject, html, text: html.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim() }),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error("Resend rejected " + type + ": " + JSON.stringify(payload));
  const { error } = await db.rpc("engagement_log_email", { p_user_id: userId, p_email_type: type, p_provider_message_id: payload.id ?? null, p_metadata: metadata });
  if (error) throw new Error("Email sent but delivery log failed: " + error.message);
  return payload.id;
}

function shell(title: string, content: string, unsubscribe?: string) {
  return `<div style="font-family:Arial,sans-serif;background:#f5f7f4;padding:28px 12px;color:#1d2a22"><div style="max-width:600px;margin:auto;background:#fff;border-radius:14px;padding:28px"><div style="font-weight:700;color:#167348;font-size:20px">FixIt 9ja</div><h2 style="font-size:22px">${title}</h2>${content}<p style="margin-top:28px">9ja is home, let's FixIt.<br><strong>FixIt 9ja</strong></p><hr style="border:0;border-top:1px solid #e5e9e5;margin:24px 0"><small style="color:#66736a">This is a service message, not a promotion. ${unsubscribe ? `<a href="${unsubscribe}">Unsubscribe from participation reminders</a>` : ""}</small></div></div>`;
}
async function getUsers() {
  const { data, error } = await db.auth.admin.listUsers({ page: 1, perPage: 1000 });
  if (error) throw error;
  return data.users;
}
async function process() {
  const now = new Date();
  const { data: state, error: stateError } = await db.rpc("engagement_get_state");
  if (stateError) throw stateError;
  const profiles = state.profiles ?? [];
  const engagements = state.engagement ?? [];
  const pendingIds = new Set(state.pending_locality_user_ids ?? []);
  const users = await getUsers();
  const byId = new Map(users.map((u: any) => [u.id, u]));
  const engagementById = new Map((engagements ?? []).map((e: any) => [e.user_id, e]));
  const summary = { locality_reminders: 0, weekly_reminders: 0, inactivity_warnings: 0, skipped: 0, errors: [] as string[] };

  for (const p of profiles ?? []) {
    const authUser = byId.get(p.id);
    const e: any = engagementById.get(p.id);
    if (!authUser?.email || !e || e.deletion_completed_at) { summary.skipped++; continue; }
    const email = authUser.email;
    const name = esc(p.display_name || "there");
    const optedIn = e.engagement_emails_enabled && !e.engagement_unsubscribed_at;

    try {
      if (!p.locality_verified && pendingIds.has(p.id) && optedIn && e.locality_reminder_count < 4 &&
          (!e.last_locality_reminder_at || now.getTime() - new Date(e.last_locality_reminder_at).getTime() >= 7 * day)) {
        const n = e.locality_reminder_count + 1;
        const link = SITE + "/";
        await sendEmail(p.id, email, "locality_verification_reminder", "Reminder: complete your FixIt locality verification",
          shell("Complete your locality verification", `<p>Hello ${name},</p><p>Your FixIt 9ja locality verification is still pending. Completing it helps ensure that community reports and participation are tied to the right locality.</p><p><a href="${link}">Continue locality verification</a></p><p>This is reminder ${n} of 4. These reminders stop after the fourth message, when your locality is verified, or if you unsubscribe.</p>`, SITE + "/functions/v1/engagement-emails?unsubscribe=" + p.id + "&sig=" + await signature(p.id)), { reminder_number: n });
        const { error } = await db.rpc("engagement_update_user", { p_user_id: p.id, p_patch: { locality_reminder_count: n, last_locality_reminder_at: now.toISOString() } });
        if (error) throw error;
        summary.locality_reminders++;
      }

      if (p.locality_verified && optedIn &&
          (!e.last_weekly_engagement_at || now.getTime() - new Date(e.last_weekly_engagement_at).getTime() >= 7 * day)) {
        let needsQuery = db.from("needs").select("id,title,category,state,lga,community,status,created_at")
          .eq("state", p.state).eq("lga", p.lga)
          .in("status", ["submitted", "under_review", "verified", "verified_qualified"])
          .order("created_at", { ascending: false }).limit(30);
        if (p.community && p.locality_verification_level === "community") needsQuery = needsQuery.eq("community", p.community);
        const { data: needs, error: needsError } = await needsQuery;
        if (needsError) throw needsError;
        const ids = (needs ?? []).map((n: any) => n.id);
        let participated = new Set<string>();
        if (ids.length) {
          const [votes, challenges] = await Promise.all([
            db.from("need_votes").select("need_id").eq("user_id", p.id).in("need_id", ids),
            db.from("need_challenges").select("need_id").eq("user_id", p.id).in("need_id", ids),
          ]);
          if (votes.error) throw votes.error;
          if (challenges.error) throw challenges.error;
          participated = new Set([...(votes.data ?? []), ...(challenges.data ?? [])].map((x: any) => x.need_id));
        }
        const topNeeds = (needs ?? []).filter((n: any) => !participated.has(n.id)).slice(0, 5);
        const { data: polls, error: pollError } = await db.from("voting_polls")
          .select("id,title,description,ends_at").eq("geographic_scope", "national")
          .eq("status", "published").lte("starts_at", now.toISOString()).gte("ends_at", now.toISOString())
          .order("ends_at", { ascending: true }).limit(3);
        if (pollError) throw pollError;
        if (topNeeds.length || (polls ?? []).length) {
          const reportHtml = topNeeds.length ? `<h3>Reports in your locality</h3><ul>${topNeeds.map((n: any) => `<li><strong>${esc(n.title)}</strong> — ${esc(n.category)} (${esc(n.community || n.lga)})</li>`).join("")}</ul>` : "<p>There are no new local reports awaiting your participation this week.</p>";
          const pollHtml = (polls ?? []).length ? `<h3>Ongoing national voting</h3><ul>${polls!.map((v: any) => `<li><strong>${esc(v.title)}</strong> — closes ${new Date(v.ends_at).toLocaleDateString("en-NG")}</li>`).join("")}</ul>` : "";
          await sendEmail(p.id, email, "weekly_participation", "Your community needs your voice this week",
            shell("Your community, your voice", `<p>Hello ${name},</p><p>Here are current FixIt activities in your locality that you have not yet participated in.</p>${reportHtml}${pollHtml}<p><a href="${SITE}">Visit FixIt 9ja</a> to take part.</p>`, SITE + "/functions/v1/engagement-emails?unsubscribe=" + p.id + "&sig=" + await signature(p.id)), { report_ids: topNeeds.map((n: any) => n.id), poll_ids: (polls ?? []).map((v: any) => v.id) });
          summary.weekly_reminders++;
        }
        const { error } = await db.rpc("engagement_update_user", { p_user_id: p.id, p_patch: { last_weekly_engagement_at: now.toISOString() } });
        if (error) throw error;
      }

      const last = e.last_activity_at ? new Date(e.last_activity_at).getTime() : new Date(authUser.created_at).getTime();
      const inactiveDays = Math.floor((now.getTime() - last) / day);
      const warnings = [
        { days: 85, type: "inactivity_day_85", col: "warning_85_sent_at", subject: "Your FixIt account has been inactive for 85 days" },
        { days: 87, type: "inactivity_day_87", col: "warning_87_sent_at", subject: "Action needed: your FixIt account may be deleted soon" },
        { days: 89, type: "inactivity_day_89", col: "warning_89_sent_at", subject: "Final reminder: your FixIt account is scheduled for deletion" },
      ] as const;
      for (const w of warnings) {
        if (inactiveDays >= w.days && !e[w.col]) {
          await sendEmail(p.id, email, w.type, w.subject,
            shell(w.subject, `<p>Hello ${name},</p><p>We have not recorded an action initiated by you on FixIt 9ja for ${w.days} days.</p><p>Under the account inactivity policy, your account is scheduled for permanent deletion after 90 consecutive days without user-initiated database activity. Sign in and take an action on FixIt if you wish to keep your account.</p><p><a href="${SITE}">Open FixIt 9ja</a></p>`));
          const patch: Record<string, string> = {}; patch[w.col] = now.toISOString();
          const { error } = await db.rpc("engagement_update_user", { p_user_id: p.id, p_patch: patch });
          if (error) throw error;
          (e as any)[w.col] = now.toISOString();
          summary.inactivity_warnings++;
        }
      }

      // Day-90 deletion: retain community reports, anonymise their reporter FK,
      // and let account-owned civic records cascade away with the profile.
      const refreshed = await db.schema("private").from("user_engagement").select("*").eq("user_id", p.id).maybeSingle();
      if (refreshed.error) throw refreshed.error;
      const current = refreshed.data as any;
      const currentLast = current?.last_activity_at ? new Date(current.last_activity_at).getTime() : last;
      const currentInactiveDays = Math.floor((now.getTime() - currentLast) / day);
      if (currentInactiveDays >= 90 && current?.warning_85_sent_at && current?.warning_87_sent_at && current?.warning_89_sent_at) {
        const { data: photoObjects, error: photoListError } = await db.storage.from("profile-photos").list(p.id, { limit: 1000 });
        if (photoListError) throw new Error("Could not inspect profile photos: " + photoListError.message);
        const photoPaths = (photoObjects ?? []).filter((x: any) => x.id).map((x: any) => p.id + "/" + x.name);
        if (photoPaths.length) {
          const { error: photoRemoveError } = await db.storage.from("profile-photos").remove(photoPaths);
          if (photoRemoveError) throw new Error("Could not remove profile photos: " + photoRemoveError.message);
        }
        const { error: donationError } = await db.from("donations").update({ donor_id: null, donor_name: null }).eq("donor_id", p.id);
        if (donationError) throw new Error("Could not anonymise donations: " + donationError.message);
        const { error: deleteError } = await db.auth.admin.deleteUser(p.id);
        if (deleteError) throw new Error("Permanent account deletion failed: " + deleteError.message);
        summary.accounts_deleted = (summary.accounts_deleted ?? 0) + 1;
      }
    } catch (err) {
      summary.errors.push(p.id + ": " + (err instanceof Error ? err.message : String(err)));
    }
  }
  return summary;
}

Deno.serve(async (req: Request) => {
  if (req.method === "GET") {
    const u = new URLSearchParams(new URL(req.url).search);
    const id = u.get("unsubscribe"), sig = u.get("sig");
    if (!id || !sig || !(await validSignature(id, sig))) return json({ error: "Invalid unsubscribe link." }, 400);
    const { error } = await db.rpc("engagement_update_user", { p_user_id: id, p_patch: { engagement_emails_enabled: false, engagement_unsubscribed_at: new Date().toISOString() } });
    if (error) return json({ error: "Unable to update email preferences." }, 500);
    return Response.redirect(SITE, 303);
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);
  const authHeader = req.headers.get("authorization") ?? "";
  const bearer = authHeader.toLowerCase().startsWith("bearer ") ? authHeader.slice(7).trim() : authHeader.trim();
  if (!CRON_SECRET || bearer !== CRON_SECRET) return json({ error: "Unauthorized." }, 401);
  try {
    const result = await process();
    return json({ success: true, ...result });
  } catch (err) {
    console.error(err);
    return json({ error: err instanceof Error ? err.message : String(err) }, 500);
  }
});
