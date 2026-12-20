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
const supabaseUrl=Deno.env.get("SUPABASE_URL")!, serviceKey=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, vapidPublic=Deno.env.get("VAPID_PUBLIC_KEY"), vapidPrivate=Deno.env.get("VAPID_PRIVATE_KEY"), vapidSubject=Deno.env.get("VAPID_SUBJECT")||"mailto:noreply@fixit9ja.org", site="https://fixit9ja.org";
const db=createClient(supabaseUrl,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
const origins=new Set(["https://fixit9ja.org","https://www.fixit9ja.org","https://localhost","capacitor://localhost","http://localhost:5173"]);
const cors=(origin:string|null)=>({"Access-Control-Allow-Origin":origin&&origins.has(origin)?origin:site,"Access-Control-Allow-Headers":"authorization, apikey, x-client-info, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin"});
const response=(body:unknown,status=200,origin:string|null=null)=>new Response(JSON.stringify(body),{status,headers:{...cors(origin),"content-type":"application/json"}});
Deno.serve(async req=>{
 const origin=req.headers.get("origin"); if(req.method==="OPTIONS")return new Response("ok",{headers:cors(origin)}); if(origin&&!origins.has(origin))return response({error:"Origin not allowed."},403,origin); if(req.method!=="POST")return response({error:"Method not allowed."},405,origin);
 const auth=(req.headers.get("authorization")||"").split(" "); const token=auth.length>1?auth.slice(1).join(" ").trim():""; if(!token)return response({error:"Sign in required."},401,origin); if(!vapidPublic||!vapidPrivate)return response({error:"Push delivery is not configured."},503,origin);
 try{
  const {data:{user},error:authError}=await db.auth.getUser(token); if(authError||!user)return response({error:"Session is invalid."},401,origin);
  const {data:actor,error:actorError}=await db.from("profiles").select("role").eq("id",user.id).single(); if(actorError||actor?.role!=="admin")return response({error:"Administrator access required."},403,origin);
  const claims=JSON.parse(atob(token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/"))); if(claims.aal!=="aal2")return response({error:"Administrator authenticator verification is required."},403,origin);
  const input=await req.json(),type=String(input.type||""); let title="",message="",target:any={},relatedId:string|null=null,excludeUser:string|null=null,url=site,verificationFilter="any";
  if(type==="announcement"){
   title=String(input.title||"").trim(); message=String(input.message||"").trim(); target={scope:input.scope||"national",state:String(input.state||"").trim(),lga:String(input.lga||"").trim(),community:String(input.community||"").trim()}; verificationFilter=String(input.verification||"any");
   if(!title||title.length>80||!message||message.length>240)return response({error:"Title must be 1–80 characters and message 1–240 characters."},400,origin);
   if(!["national","state","lga","community"].includes(target.scope))return response({error:"Invalid audience scope."},400,origin); if(!["any","verified","non_verified"].includes(verificationFilter))return response({error:"Invalid locality verification filter."},400,origin);
   if(target.scope!=="national"&&!target.state)return response({error:"Select a state."},400,origin); if(["lga","community"].includes(target.scope)&&!target.lga)return response({error:"Select an LGA."},400,origin); if(target.scope==="community"&&!target.community)return response({error:"Enter a community."},400,origin);
  }else if(type==="report"){
   relatedId=String(input.report_id||""); const {data:r,error}=await db.from("needs").select("id,title,state,lga,community,status,reporter_id").eq("id",relatedId).single(); if(error||!r||!["verified","verified_qualified"].includes(r.status))return response({error:"Only verified reports can trigger notifications."},400,origin);
   title="A report needs your attention"; message=String(r.title||"A new community report is available.").slice(0,240); target={scope:r.community?"community":"lga",state:r.state,lga:r.lga,community:r.community}; excludeUser=r.reporter_id||null; url=site+"/#home";
  }else if(type==="poll"){
   relatedId=String(input.poll_id||""); const {data:poll,error}=await db.from("voting_polls").select("id,title,geographic_scope,state,lga,community,status,starts_at,ends_at,share_token").eq("id",relatedId).single(); if(error||!poll||poll.status!=="published"||new Date(poll.ends_at)<=new Date())return response({error:"Only published, not-yet-closed voting exercises can trigger notifications."},400,origin);
   title=new Date(poll.starts_at)>new Date()?"A FixIt voting exercise is coming up":"A new FixIt voting exercise is available"; message=(String(poll.title||"A new voting exercise is available.")+(new Date(poll.starts_at)>new Date()?" · Voting opens "+new Date(poll.starts_at).toLocaleString("en-NG"):"")).slice(0,240); target={scope:poll.geographic_scope,state:poll.state,lga:poll.lga,community:poll.community}; url=site+"/#voting?poll="+encodeURIComponent(poll.share_token||poll.id);
  }else return response({error:"Unknown notification type."},400,origin);
  const scope=target.scope; let q=db.from("profiles").select("id,locality_verification_level,locality_verified"); if(type!=="announcement")q=q.eq("locality_verified",true); if(type==="announcement"&&verificationFilter==="verified")q=q.eq("locality_verified",true); if(type==="announcement"&&verificationFilter==="non_verified")q=q.eq("locality_verified",false); if(scope!=="national")q=q.ilike("state",target.state); if(scope==="lga"||scope==="community")q=q.ilike("lga",target.lga); if(scope==="community")q=q.ilike("community",target.community).eq("locality_verification_level","community");
  const {data:people,error:peopleError}=await q; if(peopleError)throw peopleError; const recipients=(people||[]).filter(p=>p.id!==excludeUser); const ids=recipients.map(p=>p.id);
  const {data:campaignRow,error:campaignError}=await db.from("push_notification_campaigns").insert({campaign_type:type,title,message,target_scope:scope,verification_filter:type==="announcement"?verificationFilter:"any",state:target.state||null,lga:target.lga||null,community:target.community||null,related_id:relatedId,created_by:user.id,target_count:0}).select("id").single(); if(campaignError){if(campaignError.code==="23505")return response({success:true,duplicate:true,delivered:0},200,origin);throw campaignError;}
  webpush.setVapidDetails(vapidSubject,vapidPublic,vapidPrivate); let webDelivered=0,nativeDelivered=0,failed=0,expired=0,attempted=0;
  for(let i=0;i<ids.length;i+=100){
   const batch=ids.slice(i,i+100);
   const [{data:subs,error:subError},{data:nativeTokens,error:nativeError}]=await Promise.all([
    db.from("push_subscriptions").select("id,user_id,endpoint,p256dh,auth").in("user_id",batch),
    db.from("native_push_tokens").select("id,user_id,token,platform").in("user_id",batch)
   ]); if(subError)throw subError; if(nativeError)throw nativeError;
   for(const sub of subs||[]){attempted++;let status="failed",code:number|null=null;try{await webpush.sendNotification({endpoint:sub.endpoint,keys:{p256dh:sub.p256dh,auth:sub.auth}},JSON.stringify({title,body:message,url,tag:relatedId?"fixit-"+type+"-"+relatedId:"fixit-announcement-"+campaignRow.id}));status="delivered";webDelivered++;}catch(err:any){code=Number(err?.statusCode)||null;if(code===404||code===410){status="expired";expired++;const {error:e}=await db.from("push_subscriptions").delete().eq("id",sub.id);if(e)console.error("Expired web subscription cleanup failed",e);}else failed++;}const {error:e}=await db.from("push_notification_deliveries").insert({campaign_id:campaignRow.id,user_id:sub.user_id,subscription_id:sub.id,status,error_code:code});if(e)throw e;}
   for(const nt of nativeTokens||[]){attempted++;let status="failed",code:number|null=null;try{const result=await sendFcm(nt.token,title,message,url,relatedId?"fixit-"+type+"-"+relatedId:"fixit-announcement-"+campaignRow.id);if(result.ok){status="delivered";nativeDelivered++;}else if(result.invalid){status="expired";expired++;const {error:e}=await db.from("native_push_tokens").delete().eq("id",nt.id);if(e)console.error("Invalid FCM token cleanup failed",e);}else{failed++;console.error("FCM delivery failed",nt.id,result.error);}}catch(e){failed++;console.error("FCM send error",nt.id,e);}const {error:e}=await db.from("push_notification_deliveries").insert({campaign_id:campaignRow.id,user_id:nt.user_id,subscription_id:null,status,error_code:code});if(e)throw e;}
  }
  const {error:updateError}=await db.from("push_notification_campaigns").update({target_count:attempted,delivered_count:webDelivered+nativeDelivered,failed_count:failed+expired}).eq("id",campaignRow.id);if(updateError)throw updateError;
  return response({success:true,campaign_id:campaignRow.id,target_users:recipients.length,target_devices:attempted,web_delivered:webDelivered,native_delivered:nativeDelivered,delivered:webDelivered+nativeDelivered,failed,expired},200,origin);
 }catch(err){console.error("push-campaign error",err);return response({error:err instanceof Error?err.message:"Notification delivery failed."},500,origin);}
});
