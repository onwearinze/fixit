import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import webpush from "npm:web-push@3.6.7";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY");
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY");
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "mailto:noreply@fixit9ja.org";
const SITE = "https://fixit9ja.org";
const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false, autoRefreshToken: false } });
const allowedOrigins = new Set(["https://fixit9ja.org", "https://www.fixit9ja.org", "http://localhost:5173"]);
const corsHeaders = (origin: string | null) => ({
  "Access-Control-Allow-Origin": origin && allowedOrigins.has(origin) ? origin : "https://fixit9ja.org",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
});
const json = (body: unknown, status = 200, origin: string | null = null) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders(origin), "content-type": "application/json" },
});

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders(origin) });
  if (origin && !allowedOrigins.has(origin)) return json({ error: "Origin not allowed." }, 403, origin);
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405, origin);
  const auth = req.headers.get("authorization") || "";
  const token = auth.match(/^Bearer\s+(.+)$/i)?.[1];
  if (!token) return json({ error: "Sign in to enable welcome notifications." }, 401, origin);
  if (!VAPID_PUBLIC || !VAPID_PRIVATE) return json({ error: "Push notifications are not configured." }, 503, origin);

  try {
    const { data: authData, error: authError } = await db.auth.getUser(token);
    const user = authData.user;
    if (authError || !user) return json({ error: "Your session could not be verified." }, 401, origin);

    const { data: engagement, error: engagementError } = await db.schema("private")
      .from("user_engagement").select("welcome_push_sent_at").eq("user_id", user.id).maybeSingle();
    if (engagementError) throw engagementError;
    if (engagement?.welcome_push_sent_at) return json({ success: true, already_sent: true }, 200, origin);

    const { data: profile, error: profileError } = await db.from("profiles")
      .select("id,display_name,state,lga,community,locality_verified,locality_verification_level")
      .eq("id", user.id).single();
    if (profileError) throw profileError;

    let title = "Welcome to FixIt 9ja";
    let body = "Thank you for joining FixIt. We bring communities together to report local needs, support genuine priorities and encourage accountability. Verify your locality to unlock local participation.";
    let url = SITE + "/#profile";

    if (profile.locality_verified) {
      let needsQuery = db.from("needs").select("id").eq("state", profile.state).eq("lga", profile.lga).limit(500);
      if (profile.community && profile.locality_verification_level === "community") needsQuery = needsQuery.eq("community", profile.community);
      const { data: localNeeds, error: needsError } = await needsQuery;
      if (needsError) throw needsError;
      const needIds = (localNeeds || []).map((n: any) => n.id);
      let participated = false;
      if (needIds.length) {
        const [reports, votes, challenges] = await Promise.all([
          db.from("needs").select("id").eq("reporter_id", user.id).in("id", needIds).limit(1),
          db.from("need_votes").select("need_id").eq("user_id", user.id).in("need_id", needIds).limit(1),
          db.from("need_challenges").select("need_id").eq("user_id", user.id).in("need_id", needIds).limit(1),
        ]);
        if (reports.error) throw reports.error;
        if (votes.error) throw votes.error;
        if (challenges.error) throw challenges.error;
        participated = !!(reports.data?.length || votes.data?.length || challenges.data?.length);
        if (!participated) {
          const { data: claims, error: claimsError } = await db.from("govrep_claims").select("id").in("need_id", needIds).limit(500);
          if (claimsError) throw claimsError;
          const claimIds = (claims || []).map((c: any) => c.id);
          if (claimIds.length) {
            const { data: assessments, error: assessmentError } = await db.from("govrep_claim_votes")
              .select("claim_id").eq("user_id", user.id).in("claim_id", claimIds).limit(1);
            if (assessmentError) throw assessmentError;
            participated = !!assessments?.length;
          }
        }
      }
      if (participated) {
        body = "Thank you for joining FixIt 9ja and already taking part in your locality. FixIt helps residents report community needs, support priorities and assess public responses. Keep your voice active—your participation helps move local issues forward.";
        url = SITE + "/#home";
      } else {
        body = "Thank you for joining FixIt 9ja. Your locality is verified—now make your voice count. Explore reports in your area, support or challenge them, and assess government responses. FixIt turns community voices into visible priorities.";
        url = SITE + "/#home";
      }
    }

    const { data: subscriptions, error: subError } = await db.from("push_subscriptions")
      .select("id,endpoint,p256dh,auth").eq("user_id", user.id);
    if (subError) throw subError;
    if (!subscriptions?.length) return json({ success: true, sent: 0, reason: "No active push subscription." }, 200, origin);

    webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);
    let delivered = 0;
    for (const sub of subscriptions) {
      try {
        await webpush.sendNotification(
          { endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth } },
          JSON.stringify({ title, body, url, tag: "fixit-welcome-once" }),
        );
        delivered++;
      } catch (pushError: any) {
        if (pushError?.statusCode === 404 || pushError?.statusCode === 410) {
          await db.from("push_subscriptions").delete().eq("id", sub.id);
        } else {
          console.error("Welcome push delivery failed", user.id, pushError);
        }
      }
    }
    if (delivered > 0) {
      const { error: updateError } = await db.schema("private").from("user_engagement")
        .update({ welcome_push_sent_at: new Date().toISOString() }).eq("user_id", user.id);
      if (updateError) throw updateError;
    }
    return json({ success: delivered > 0, sent: delivered, attempted: subscriptions.length }, 200, origin);
  } catch (error) {
    console.error("Welcome push failed", error);
    return json({ error: error instanceof Error ? error.message : "Welcome notification failed." }, 500, origin);
  }
});
