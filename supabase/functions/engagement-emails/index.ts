import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import webpush from "npm:web-push@3.6.7";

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
const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY");
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY");
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "mailto:noreply@fixit9ja.org";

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
  return `<div style="margin:0;background:#f3f6f1;padding:24px 10px;font-family:Arial,sans-serif;color:#203128"><div style="max-width:600px;margin:0 auto;background:#fff;border:1px solid #e4eadf;border-radius:14px;overflow:hidden"><div style="background:#176b43;padding:22px 20px;text-align:center"><img src="${SITE}/fixit-logo.png" width="76" height="76" alt="FixIt 9ja" style="display:block;width:76px;height:76px;object-fit:contain;margin:0 auto 9px"><div style="font-size:23px;font-weight:800;color:#fff;letter-spacing:.2px">Let's FixIt, 9ja.</div><div style="height:4px;width:74px;background:#f28c28;margin:14px auto 0;border-radius:4px"></div></div><div style="padding:26px 24px"><h2 style="font-size:22px;line-height:1.3;margin:0 0 18px;color:#173d2a">${title}</h2>${content}<div style="margin-top:30px;padding-top:18px;border-top:1px solid #e7ece5;text-align:center"><div style="font-size:12px;font-weight:700;color:#176b43">Help bring development to the community where you live.</div><div style="font-size:11px;color:#758078;margin-top:8px">FixIt 9ja · 9ja is home, let's FixIt.</div><div style="font-size:10px;color:#879188;margin-top:14px">This is a service message, not a promotion. ${unsubscribe ? `<a style="color:#176b43" href="${unsubscribe}">Unsubscribe from participation reminders</a>` : ""}</div></div></div></div></div>`;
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
    const users = await getUsers();
  const byId = new Map(users.map((u: any) => [u.id, u]));
  const engagementById = new Map((engagements ?? []).map((e: any) => [e.user_id, e]));
  const summary: any = { locality_reminders: 0, locality_pushes: 0, weekly_reminders: 0, inactivity_warnings: 0, skipped: 0, errors: [] as string[] };

  for (const p of profiles ?? []) {
    const authUser = byId.get(p.id);
    const e: any = engagementById.get(p.id);
    if (!authUser?.email || !e || e.deletion_completed_at) { summary.skipped++; continue; }
    const email = authUser.email;
    const name = esc(p.display_name || "there");
    const optedIn = e.engagement_emails_enabled && !e.engagement_unsubscribed_at;

    try {
      if (!p.locality_verified && optedIn && e.locality_reminder_count < 4 &&
          (!e.last_locality_reminder_at || now.getTime() - new Date(e.last_locality_reminder_at).getTime() >= 7 * day)) {
        const n = e.locality_reminder_count + 1;
        const link = SITE;
        await sendEmail(p.id, email, "locality_verification_reminder", "Reminder: complete your FixIt locality verification",
          shell("Complete your locality verification", `<p>Hello ${name},</p><p>Your FixIt 9ja account is not yet locality verified. Verification helps ensure that location-based participation reflects the community where you live.</p><h3 style="color:#176b43">How to complete verification</h3><ol><li><strong>Sign in</strong> at <a href="${link}">fixit9ja.org</a>.</li><li>Open <strong>My profile</strong> and check that your state, LGA and community accurately describe your residence.</li><li>Select <strong>Request locality verification</strong>.</li><li>When prompted, allow your browser to access your device location. For automatic matching, be physically present in the locality you declared and enable your device's location service.</li><li>Submit the request. If automatic matching is unsuccessful, FixIt may send it for administrative review.</li><li>Return to your profile to check whether it shows <strong>Community verified</strong> or <strong>LGA verified</strong>.</li></ol><p><strong>Location tip:</strong> If the location check fails, enable precise location, check your internet connection, make sure your browser has location permission, and retry while within your declared locality. Do not select a locality where you do not live.</p><p><a style="display:inline-block;background:#176b43;color:#fff;text-decoration:none;padding:12px 18px;border-radius:7px;font-weight:700" href="${link}/#profile">Open FixIt and verify my locality</a></p><p style="font-size:12px;color:#65736a">This is reminder ${n} of 4. Reminders stop when your locality is verified, after the fourth reminder, or if you unsubscribe from participation reminders.</p>`, SITE + "/functions/v1/engagement-emails?unsubscribe=" + p.id + "&sig=" + await signature(p.id)), { reminder_number: n });
        const { error } = await db.rpc("engagement_update_user", { p_user_id: p.id, p_patch: { locality_reminder_count: n, last_locality_reminder_at: now.toISOString() } });
        if (error) throw error;
        summary.locality_reminders++;
      }

      if (!p.locality_verified && VAPID_PUBLIC && VAPID_PRIVATE && (e.locality_push_count ?? 0) < 4 &&
          (!e.last_locality_push_at || now.getTime() - new Date(e.last_locality_push_at).getTime() >= 7 * day)) {
        webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);
        const { data: subscriptions, error: subError } = await db.from("push_subscriptions").select("id,endpoint,p256dh,auth").eq("user_id", p.id);
        if (subError) throw subError;
        let delivered = 0;
        for (const sub of subscriptions ?? []) {
          try {
            await webpush.sendNotification({ endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } }, JSON.stringify({ title: "Your community needs your voice", body: "Complete your FixIt locality verification. Tap for a step-by-step guide.", url: SITE + "/#profile", tag: "fixit-locality-verification" }));
            delivered++;
          } catch (pushError: any) {
            if (pushError?.statusCode === 404 || pushError?.statusCode === 410) await db.from("push_subscriptions").delete().eq("id", sub.id);
            else console.error("Push delivery failed", p.id, pushError);
          }
        }
        if (delivered > 0) {
          const nextCount = (e.locality_push_count ?? 0) + 1;
          const { error } = await db.rpc("engagement_update_user", { p_user_id: p.id, p_patch: { locality_push_count: nextCount, last_locality_push_at: now.toISOString() } });
          if (error) throw error;
          e.locality_push_count = nextCount; e.last_locality_push_at = now.toISOString();
          summary.locality_pushes = (summary.locality_pushes ?? 0) + delivered;
        }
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
