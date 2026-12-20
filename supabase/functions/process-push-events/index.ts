import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import webpush from "npm:web-push@3.6.7";
import { SignJWT, importPKCS8 } from "npm:jose@5.9.6";
const FIREBASE_SERVICE_ACCOUNT = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
let cachedFcmToken: { value: string; expiresAt: number } | null = null;
async function getFcmAccessToken(): Promise<{ token: string; projectId: string }> {
  if (!FIREBASE_SERVICE_ACCOUNT) throw new Error("Firebase service account is not configured.");
  const sa = JSON.parse(FIREBASE_SERVICE_ACCOUNT);
  if (!sa.project_id || !sa.client_email || !sa.private_key) throw new Error("Firebase service account JSON is incomplete.");
  if (cachedFcmToken && cachedFcmToken.expiresAt > Date.now() + 60_000) return { token: cachedFcmToken.value, projectId: sa.project_id };
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" }).setIssuer(sa.client_email).setSubject(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token").setIssuedAt().setExpirationTime("1h").sign(key);
  const form = new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion });
  const response = await fetch("https://oauth2.googleapis.com/token", { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" }, body: form });
  const data = await response.json();
  if (!response.ok || !data.access_token) throw new Error("Firebase OAuth token exchange failed: " + (data.error_description || data.error || response.status));
  cachedFcmToken = { value: data.access_token, expiresAt: Date.now() + Number(data.expires_in || 3600) * 1000 };
  return { token: data.access_token, projectId: sa.project_id };
}
async function sendFcm(token: string, title: string, body: string, url: string, tag: string) {
  const auth = await getFcmAccessToken();
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.projectId}/messages:send`, {
    method: "POST", headers: { authorization: `Bearer ${auth.token}`, "content-type": "application/json" },
    body: JSON.stringify({ message: { token, notification: { title, body }, data: { url, tag }, android: { priority: "HIGH", notification: { channel_id: "fixit_updates", click_action: "FCM_PLUGIN_ACTIVITY" } }, apns: { payload: { aps: { sound: "default" } } } } })
  });
  const result = await response.json().catch(() => ({}));
  if (!response.ok) {
    const details = JSON.stringify(result);
    const invalid = details.includes("UNREGISTERED") || details.includes("registration-token-not-registered");
    return { ok: false, invalid, error: details.slice(0, 1000) };
  }
  return { ok: true, invalid: false, error: null };
}
const URL=Deno.env.get("SUPABASE_URL")!, SERVICE_KEY=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, CRON_SECRET=Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET")!, VAPID_PUBLIC=Deno.env.get("VAPID_PUBLIC_KEY")!, VAPID_PRIVATE=Deno.env.get("VAPID_PRIVATE_KEY")!, VAPID_SUBJECT=Deno.env.get("VAPID_SUBJECT")||"mailto:noreply@fixit9ja.org";
const db=createClient(URL,SERVICE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"content-type":"application/json"}});
Deno.serve(async(req)=>{
 if(req.method!=="POST")return json({error:"Method not allowed."},405);
 if(!CRON_SECRET||req.headers.get("authorization")!==`Bearer ${CRON_SECRET}`)return json({error:"Unauthorized."},401);
 if(!VAPID_PUBLIC||!VAPID_PRIVATE)return json({error:"Web Push is not configured."},503);
 try{
  const {data:events,error}=await db.from("fixit_push_event_queue").select("id,user_id,title,message,target_url,attempts").eq("status","pending").order("created_at").limit(100);if(error)throw error;
  webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC,VAPID_PRIVATE);let delivered=0,failed=0,expired=0,empty=0,webDelivered=0,nativeDelivered=0;
  for(const event of events||[]){
   const [{data:subs,error:se},{data:nativeTokens,error:ne}]=await Promise.all([db.from("push_subscriptions").select("id,endpoint,p256dh,auth").eq("user_id",event.user_id),db.from("native_push_tokens").select("id,token").eq("user_id",event.user_id)]);if(se)throw se;if(ne)throw ne;
   if(!(subs?.length)&&!(nativeTokens?.length)){empty++;await db.from("fixit_push_event_queue").update({status:"failed",attempts:event.attempts+1,last_error:"No active push subscription or native token.",processed_at:new Date().toISOString()}).eq("id",event.id);continue;}
   let sent=false,hadFailure=false,wasExpired=false;
   for(const sub of subs||[]){try{await webpush.sendNotification({endpoint:sub.endpoint,keys:{p256dh:sub.p256dh,auth:sub.auth}},JSON.stringify({title:event.title,body:event.message,url:event.target_url,tag:`fixit-event-${event.id}`}));sent=true;webDelivered++;}catch(err:any){const code=Number(err?.statusCode)||0;if(code===404||code===410){wasExpired=true;await db.from("push_subscriptions").delete().eq("id",sub.id);}else hadFailure=true;}}
   for(const nt of nativeTokens||[]){try{const result=await sendFcm(nt.token,event.title,event.message,event.target_url,`fixit-event-${event.id}`);if(result.ok){sent=true;nativeDelivered++;}else if(result.invalid){wasExpired=true;await db.from("native_push_tokens").delete().eq("id",nt.id);}else hadFailure=true;}catch(e){hadFailure=true;console.error("FCM event delivery failed",nt.id,e);}}
   const status=sent?"delivered":wasExpired?"expired":"failed";await db.from("fixit_push_event_queue").update({status,attempts:event.attempts+1,last_error:sent?null:hadFailure?"One or more push deliveries failed.":"All push tokens expired.",processed_at:new Date().toISOString()}).eq("id",event.id);
   if(sent)delivered++;else if(wasExpired)expired++;else failed++;
  }
  return json({success:true,processed:(events||[]).length,delivered,web_delivered:webDelivered,native_delivered:nativeDelivered,failed,expired,no_subscription:empty});
 }catch(error){console.error("push event worker",error);return json({error:error instanceof Error?error.message:"Push event processing failed."},500);}
});
