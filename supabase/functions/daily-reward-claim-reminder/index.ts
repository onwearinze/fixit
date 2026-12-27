import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import webpush from "npm:web-push@3.6.7";
import { SignJWT, importPKCS8 } from "npm:jose@5.9.6";
import { buildStreakReminderContent } from "../_shared/streak-reminder-content.ts";

const URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CRON_SECRET = Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET") || "";
const RESEND = Deno.env.get("RESEND_API_KEY") || "";
const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY") || "";
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY") || "";
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "mailto:noreply@fixit9ja.org";
const FIREBASE_SERVICE_ACCOUNT = Deno.env.get("FIREBASE_SERVICE_ACCOUNT") || "";
const SITE = "https://fixit9ja.org";
const db = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
const localDate = () => new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Lagos", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
const esc = (s: unknown) => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

let fcmCache: { token: string; projectId: string; expiresAt: number } | null = null;
async function getFcmAuth() {
  if (!FIREBASE_SERVICE_ACCOUNT) throw new Error("FCM is not configured");
  const sa = JSON.parse(FIREBASE_SERVICE_ACCOUNT);
  if (fcmCache && fcmCache.expiresAt > Date.now() + 60000) return fcmCache;
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" }).setIssuer(sa.client_email).setSubject(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token").setIssuedAt().setExpirationTime("1h").sign(key);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  const data = await response.json();
  if (!response.ok || !data.access_token) throw new Error("FCM authentication failed: " + JSON.stringify(data));
  fcmCache = { token: data.access_token, projectId: sa.project_id, expiresAt: Date.now() + Number(data.expires_in || 3600) * 1000 };
  return fcmCache;
}

async function sendNative(token: string, title: string, body: string) {
  const auth = await getFcmAuth();
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.projectId}/messages:send`, {
    method: "POST", headers: { authorization: `Bearer ${auth.token}`, "content-type": "application/json" },
    body: JSON.stringify({ message: { token, notification: { title, body }, data: { url: SITE, tag: "fixit-streak-reminder" },
      android: { priority: "HIGH", notification: { channel_id: "fixit_updates", click_action: "FCM_PLUGIN_ACTIVITY" } },
      apns: { payload: { aps: { sound: "default" } } } } }),
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) {
    const detail = JSON.stringify(result);
    const invalid = detail.includes("UNREGISTERED") || detail.includes("registration-token-not-registered");
    return { ok: false, invalid, error: detail.slice(0, 800) };
  }
  return { ok: true, invalid: false, error: null };
}

async function sendMail(email: string, name: string, title: string, body: string) {
  if (!RESEND) throw new Error("RESEND_API_KEY is not configured");
  const safeTitle = esc(title);
  const safeBody = esc(body);
  const html = `<div style="margin:0;background:#f3f6f1;padding:24px 10px;font-family:Arial,sans-serif;color:#203128"><div style="max-width:560px;margin:0 auto;background:#fff;border:1px solid #e4eadf;border-radius:14px;overflow:hidden"><div style="background:#176b43;padding:22px;text-align:center;color:#fff;font-size:22px;font-weight:800">FixIt 9ja</div><div style="padding:26px"><h2 style="color:#173d2a">${safeTitle}</h2><p>Hello ${esc(name || "there")},</p><p>${safeBody}</p><p>Complete any outstanding requirement before midnight West Africa Time (WAT).</p><div style="margin:22px 0;padding:15px;background:#f3f7f2;border-radius:9px"><strong style="color:#176b43">Stay connected</strong><p>Enable FixIt push notifications so you can receive timely reminders and important community updates.</p></div><p style="margin:28px 0"><a href="${SITE}" style="display:inline-block;background:#176b43;color:#fff;text-decoration:none;padding:13px 20px;border-radius:7px;font-weight:700">Open FixIt</a></p><p style="font-size:12px;color:#718078">FixIt 9ja · 9ja is home, let's FixIt.</p></div></div></div>`;
  const response = await fetch("https://api.resend.com/emails", { method: "POST",
    headers: { authorization: "Bearer " + RESEND, "content-type": "application/json" },
    body: JSON.stringify({ from: "FixIt 9ja <noreply@fixit9ja.org>", to: [email], subject: title, html, text: `Hello ${name || "there"}, ${body} Complete any outstanding requirement before midnight WAT. Open FixIt: ${SITE}` }),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error("Resend rejected email: " + JSON.stringify(payload));
  return String(payload.id || "");
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const bearer = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "").trim();
  if (!CRON_SECRET || bearer !== CRON_SECRET) return json({ error: "Unauthorized" }, 401);

  try {
    const date = localDate();
    const { data: candidates, error: candidateError } = await db.rpc("fixit_get_daily_streak_reminder_candidates");
    if (candidateError) throw candidateError;

    if (VAPID_PUBLIC && VAPID_PRIVATE) webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);
    let pushSent = 0, emailSent = 0, skippedNoContact = 0, skippedDuplicate = 0, failed = 0;
    let mainOnly = 0, powerOnly = 0, both = 0;
    const errors: string[] = [];

    for (const candidate of candidates || []) {
      const content = buildStreakReminderContent(candidate, date);
      if (!content) continue;
      if (content.mainPending && content.powerPending) both++;
      else if (content.mainPending) mainOnly++;
      else if (content.powerPending) powerOnly++;

      const reminderContext = {
        local_date: date,
        timezone: "Africa/Lagos",
        main_claim_pending: content.mainPending,
        power_action_pending: content.powerPending,
        main_mode: content.mainMode,
        power_mode: content.powerMode,
      };
      const { data: reservation, error: reserveError } = await db.from("fixit_daily_reward_reminder_deliveries")
        .insert({ user_id: candidate.user_id, local_date: date, channel: "none", status: "processing", reminder_context: reminderContext })
        .select("id").maybeSingle();
      if (reserveError?.code === "23505") { skippedDuplicate++; continue; }
      if (reserveError) throw reserveError;
      if (!reservation) continue;

      try {
        const [{ data: webSubs, error: webError }, { data: nativeTokens, error: nativeError }] = await Promise.all([
          db.from("push_subscriptions").select("id,endpoint,p256dh,auth").eq("user_id", candidate.user_id),
          db.from("native_push_tokens").select("id,token").eq("user_id", candidate.user_id),
        ]);
        if (webError) throw webError;
        if (nativeError) throw nativeError;
        let delivered = 0;
        const devices = (webSubs?.length || 0) + (nativeTokens?.length || 0);

        for (const sub of webSubs || []) {
          if (!VAPID_PUBLIC || !VAPID_PRIVATE) continue;
          try {
            await webpush.sendNotification({ endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } },
              JSON.stringify({ title: content.title, body: content.body, url: SITE, tag: "fixit-streak-reminder-" + date }));
            delivered++;
          } catch (e: any) {
            if (e?.statusCode === 404 || e?.statusCode === 410) await db.from("push_subscriptions").delete().eq("id", sub.id);
            else console.error("Web push failed", candidate.user_id, e);
          }
        }
        for (const nt of nativeTokens || []) {
          try {
            const result = await sendNative(nt.token, content.title, content.body);
            if (result.ok) delivered++;
            else if (result.invalid) await db.from("native_push_tokens").delete().eq("id", nt.id);
            else console.error("Native push failed", candidate.user_id, result.error);
          } catch (e) { console.error("Native push error", candidate.user_id, e); }
        }

        if (delivered > 0) {
          const { error: updateError } = await db.from("fixit_daily_reward_reminder_deliveries")
            .update({ channel: "push", status: "sent", push_devices: devices, push_delivered: delivered, reminder_context: reminderContext, updated_at: new Date().toISOString() })
            .eq("id", reservation.id);
          if (updateError) throw updateError;
          pushSent++;
        } else if (candidate.email) {
          const messageId = await sendMail(candidate.email, candidate.display_name || "there", content.title, content.body);
          await db.rpc("engagement_log_email", { p_user_id: candidate.user_id, p_email_type: "daily_reward_claim_reminder", p_provider_message_id: messageId || null, p_metadata: { ...reminderContext, fallback_for_push: true } });
          const { error: updateError } = await db.from("fixit_daily_reward_reminder_deliveries")
            .update({ channel: "email", status: "sent", push_devices: devices, provider_message_id: messageId || null, reminder_context: reminderContext, updated_at: new Date().toISOString() })
            .eq("id", reservation.id);
          if (updateError) throw updateError;
          emailSent++;
        } else {
          await db.from("fixit_daily_reward_reminder_deliveries")
            .update({ status: "skipped", push_devices: devices, error: "No push subscription or email address", reminder_context: reminderContext, updated_at: new Date().toISOString() })
            .eq("id", reservation.id);
          skippedNoContact++;
        }
      } catch (e) {
        const detail = e instanceof Error ? e.message : String(e);
        await db.from("fixit_daily_reward_reminder_deliveries")
          .update({ status: "failed", error: detail.slice(0, 1000), reminder_context: reminderContext, updated_at: new Date().toISOString() })
          .eq("id", reservation.id);
        failed++;
        errors.push(candidate.user_id + ": " + detail.slice(0, 250));
      }
    }

    return json({ success: true, local_date: date, timezone: "Africa/Lagos", candidates: (candidates || []).length,
      main_only: mainOnly, power_only: powerOnly, both, push_sent: pushSent, email_sent: emailSent,
      skipped_duplicate: skippedDuplicate, skipped_no_contact: skippedNoContact, failed, errors: errors.slice(0, 20) });
  } catch (e) {
    console.error("daily-reward-reminder failed", e);
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
