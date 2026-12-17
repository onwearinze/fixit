import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
const url=Deno.env.get("SUPABASE_URL")!, service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, resend=Deno.env.get("RESEND_API_KEY");
const site="https://fixit9ja.org", from="FixIt 9ja <noreply@fixit9ja.org>";
const db=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
const out=(x:unknown,s=200)=>new Response(JSON.stringify(x),{status:s,headers:{"content-type":"application/json","cache-control":"no-store","access-control-allow-origin":"*","access-control-allow-headers":"authorization, x-client-info, apikey, content-type","access-control-allow-methods":"GET, POST, OPTIONS"}});
const esc=(x:unknown)=>String(x??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]!));
async function sig(id:string){const k=await crypto.subtle.importKey("raw",new TextEncoder().encode(service),{name:"HMAC",hash:"SHA-256"},false,["sign"]);const b=await crypto.subtle.sign("HMAC",k,new TextEncoder().encode("fixit-engagement-unsubscribe:"+id));return btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/g,"");}
function html(name:string,verified:boolean,unsub:string){
 const locality=verified
 ? "<h3>Your locality is verified. Now take part!</h3><p>Visit FixIt to see activities you have not yet participated in. Support genuine community reports, challenge inaccurate information responsibly, take part in eligible polls and assess Government Representative claims where available.</p><p><a href='"+site+"'>Explore FixIt activities</a></p>"
 : "<h3>Have you verified your locality?</h3><p>Locality verification connects your account to where you live and enables location-based participation.</p><ol><li>Sign in at <a href='"+site+"'>fixit9ja.org</a>.</li><li>Open <b>My Profile</b> and confirm your State, LGA and Community accurately describe your residence.</li><li>Select <b>Request locality verification</b>.</li><li>Allow your browser to access your device's precise location. For automatic matching, be physically present in your declared locality.</li><li>Submit the request. If GPS matching is unsuccessful, your request may be referred for administrative review.</li><li>Return to your profile to check your verification status.</li></ol><p>If the location check fails, enable precise location on your phone, allow browser location access, check your internet connection and retry while in your declared locality. Do not declare a place where you do not live.</p><p><a href='"+site+"/#profile'>Open My Profile</a></p>";
 const parts=[
 "<!doctype html><html><body style='margin:0;background:#f3f6f1;padding:24px 10px;font-family:Arial,sans-serif;color:#203128'><div style='max-width:620px;margin:auto;background:#fff;border:1px solid #e4eadf;border-radius:14px;overflow:hidden'>",
 "<header style='background:#176b43;padding:24px;text-align:center;color:white'><img src='"+site+"/fixit-logo.png' width='76' height='76' alt='FixIt 9ja'><div style='font-size:24px;font-weight:800'>Let's FixIt, 9ja.</div><div style='height:4px;width:74px;background:#f28c28;margin:14px auto'></div></header>",
 "<main style='padding:26px 24px;line-height:1.65'><h2 style='color:#173d2a'>Important FixIt 9ja update</h2><p>Hello "+name+",</p><p>Thank you for being part of FixIt 9ja. Here are new opportunities to stay informed, participate in community development and earn reward points.</p>",
 "<h3>1. Enable push notifications</h3><p>Enable browser push notifications to receive updates about new community reports, voting exercises and other important FixIt activities. Sign in, open <b>My Profile</b>, enable <b>Push Notifications</b> and allow notifications when your browser asks.</p>",
 "<h3>2. Earn by referring friends and family</h3><p>Share your personal referral link or code from My Profile. Earn <b>3 qualifying reward points</b> for each person you refer who completes LGA or Community locality verification. Referral codes are optional for new users.</p>",
 "<h3>3. Earn 5 points every day</h3><p>Earn <b>5 qualifying reward points each day</b> simply by opening FixIt. Make it part of your daily routine: visit, stay informed and help your community.</p>",
 locality,
 "<h3>Report the needs of your community</h3><p>Is your road neglected? Is a health centre abandoned, clean water unavailable, or a school, drainage system, electricity supply or public facility in need of attention?</p><p>Do not just complain. <b>Report genuine community needs on FixIt.</b> Your report gives residents a way to support the issue and helps make local priorities visible to those who can act.</p><p><a href='"+site+"'>Report a community need</a></p>",
 "<h3>A possibility for FixIt's future</h3><p>We are exploring potential blockchain integration with the Solana ecosystem. One possibility being considered is converting qualifying FixIt reward points into blockchain-transferable tokens in the future. This remains exploratory: no token has been launched, and no conversion, financial value or redemption is currently promised or guaranteed.</p>",
 "<p><b>9ja is home, let's FixIt.</b></p><p>Thank you for helping make community needs visible and turn collective voices into meaningful action.</p></main>",
 "<footer style='padding:18px 24px;border-top:1px solid #e7ece5;text-align:center;color:#758078;font-size:11px'>FixIt 9ja · Help bring development to the community where you live.<br><br>This is a service announcement. <a href='"+unsub+"'>Unsubscribe from participation emails</a>.</footer></div></body></html>"
 ];return parts.join("");
}
async function allUsers(){const a:any[]=[];for(let page=1;page<=100;page++){const {data,error}=await db.auth.admin.listUsers({page,perPage:1000});if(error)throw error;a.push(...data.users);if(data.users.length<1000)break;}return a;}
async function getRecipients(){const {data:s,error}=await db.rpc("engagement_get_state");if(error)throw error;const ps=s?.profiles??[],es=s?.engagement??[],em=new Map(es.map((e:any)=>[e.user_id,e])),us=await allUsers(),um=new Map(us.map((u:any)=>[u.id,u]));const all=ps.map((p:any)=>{const u:any=um.get(p.id),e:any=em.get(p.id);return{id:p.id,email:u?.email,name:p.display_name||"there",verified:!!p.locality_verified,opted:!!e?.engagement_emails_enabled&&!e?.engagement_unsubscribed_at&&!e?.deletion_completed_at,deleted:!!e?.deletion_completed_at};}).filter((x:any)=>x.email&&!x.deleted);return{all,eligible:all.filter((x:any)=>x.opted)};}
async function sendOne(u:any,emailType:string,custom:any,campaignVersion:number){
 if(!resend)throw new Error("RESEND_API_KEY is missing.");
 const unsub=url+"/functions/v1/announcement-broadcast?unsubscribe="+encodeURIComponent(u.id)+"&sig="+encodeURIComponent(await sig(u.id));
 const fallback=html(esc(u.name),u.verified,unsub);
 const body=custom?.body?`<!doctype html><html><body style="font-family:Arial,sans-serif;line-height:1.65;color:#203128"><main style="max-width:620px;margin:auto;padding:24px"><p>Hello ${esc(u.name)},</p>${esc(custom.body).replace(/\r?\n/g,"<br>")}<p><a href="${unsub}">Unsubscribe from participation emails</a></p></main></body></html>`:fallback;
 const subject=String(custom?.title||"Important FixIt 9ja Update: Stay Informed, Participate and Earn Rewards");
 const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+resend,"Content-Type":"application/json","Idempotency-Key":"fixit-announcement-"+campaignVersion+"-"+u.id},body:JSON.stringify({from,to:[u.email],subject,html:body,text:body.replace(/<[^>]*>/g," ").replace(/\s+/g," ").trim(),headers:{"List-Unsubscribe":"<"+unsub+">","List-Unsubscribe-Post":"List-Unsubscribe=One-Click"}})});
 const p=await r.json().catch(()=>({}));if(!r.ok)throw new Error("Resend rejected: "+JSON.stringify(p));
 const {error:deliveryError}=await db.from("fixit_email_announcement_deliveries").update({status:"sent",provider_message_id:p.id??null,last_error:null,updated_at:new Date().toISOString()}).eq("campaign_version",campaignVersion).eq("user_id",u.id);
 if(deliveryError)throw new Error("Email accepted but campaign delivery status could not be saved: "+deliveryError.message);
 const {error}=await db.rpc("engagement_log_email",{p_user_id:u.id,p_email_type:emailType,p_provider_message_id:p.id??null,p_metadata:{campaign:emailType,locality_verified:u.verified}});
 if(error)console.error("Legacy email log could not be updated after durable campaign success:",error.message);
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:{"access-control-allow-origin":"*","access-control-allow-headers":"authorization, x-client-info, apikey, content-type","access-control-allow-methods":"GET, POST, OPTIONS"}});
 if(req.method==="GET" || (req.method==="POST" && new URL(req.url).searchParams.has("unsubscribe"))){
  if(req.method==="POST"){const form=await req.text();if(!form.includes("List-Unsubscribe=One-Click"))return out({error:"Invalid unsubscribe request."},400);}
const q=new URL(req.url).searchParams,id=q.get("unsubscribe"),s=q.get("sig");if(!id||!s||s!==await sig(id))return out({error:"Invalid unsubscribe link."},400);const {error}=await db.rpc("engagement_update_user",{p_user_id:id,p_patch:{engagement_emails_enabled:false,engagement_unsubscribed_at:new Date().toISOString()}});if(error)return out({error:"Unable to update email preferences."},500);return Response.redirect(site,303);}
 if(req.method!=="POST")return out({error:"Method not allowed."},405);
 try{
  const token=(req.headers.get("authorization")||"").replace(/^Bearer\s+/i,"").trim();if(!token)return out({error:"Administrator sign-in required."},401);
  const {data:a,error:ae}=await db.auth.getUser(token);if(ae||!a.user)return out({error:"Invalid session."},401);
  const {data:p,error:pe}=await db.from("profiles").select("role").eq("id",a.user.id).single();if(pe||p?.role!=="admin")return out({error:"Administrator access required."},403);
  const claims=JSON.parse(atob(token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/")));if(claims.aal!=="aal2")return out({error:"Administrator AAL2 verification required."},403);
  const b=await req.json().catch(()=>({}));

  if(b.action==="reset"){
   if(b.confirmation!=="RESET FIXIT ANNOUNCEMENT")return out({error:"Reset confirmation phrase is required."},400);
   const {data:reset,error:resetError}=await db.rpc("fixit_reset_email_announcement_campaign",{p_actor_id:a.user.id});
   if(resetError)throw resetError;
   return out({success:true,campaign_version:reset?.campaign_version,reset_at:reset?.reset_at,message:"A new email announcement cycle is ready. No email has been sent."});
  }

  if(b.action==="diagnose"){
   if(!resend)return out({
    success:false,
    api_key_configured:false,
    resend_api_reachable:false,
    sender_domain_verified:false,
    error:"RESEND_API_KEY is not configured."
   },200);

   const check=await fetch("https://api.resend.com/domains",{
    headers:{Authorization:"Bearer "+resend}
   });

   const payload=await check.json().catch(()=>({}));

   if(!check.ok){
    console.error("Resend diagnostic failed",{
     status:check.status,
     error:payload.message||payload.name||"Unknown Resend error"
    });
    return out({
     success:false,
     api_key_configured:true,
     resend_api_reachable:true,
     sender_domain_verified:false,
     resend_status:check.status,
     error:payload.message||payload.name||"Resend rejected the request."
    },200);
   }

   const domains=Array.isArray(payload.data)?payload.data:[];
   const domain=domains.find(
    (d:any)=>String(d.name||"").toLowerCase()==="fixit9ja.org"
   );

   return out({
    success:true,
    api_key_configured:true,
    resend_api_reachable:true,
    sender_domain_found:!!domain,
    sender_domain_verified:domain?.status==="verified",
    sender_domain_status:domain?.status??"not_found",
    sender_domain:"fixit9ja.org"
   });
  }

  const {data:state,error:stateError}=await db.from("fixit_email_announcement_state").select("campaign_version").eq("id",true).single();if(stateError)throw stateError;
  const campaignVersion=Number(state.campaign_version)||1;
  const emailType="fixit_service_announcement_v"+campaignVersion;
  const {data:customContent}=await db.from("site_content").select("title,body").eq("content_key","service_announcement").eq("published",true).maybeSingle();
  const {all,eligible}=await getRecipients();
  const {data:deliveryRows,error:deliveryError}=await db.from("fixit_email_announcement_deliveries").select("user_id,status").eq("campaign_version",campaignVersion);if(deliveryError)throw deliveryError;
  const deliveryMap=new Map((deliveryRows||[]).map((x:any)=>[x.user_id,x.status]));
  const sent=new Set((deliveryRows||[]).filter((x:any)=>x.status==="sent").map((x:any)=>x.user_id));
  const inFlight=new Set((deliveryRows||[]).filter((x:any)=>x.status==="sending").map((x:any)=>x.user_id));
  const pending=eligible.filter((x:any)=>!sent.has(x.id)&&!inFlight.has(x.id));
  const failedCount=(deliveryRows||[]).filter((x:any)=>x.status==="failed").length;
  if(b.action==="preview")return out({success:true,campaign_version:campaignVersion,total_registered_with_email:all.length,eligible_opted_in:eligible.length,opted_out_or_disabled:all.length-eligible.length,already_sent:sent.size,failed:failedCount,sending:inFlight.size,remaining_to_send:pending.length,unverified_eligible:eligible.filter((x:any)=>!x.verified).length,verified_eligible:eligible.filter((x:any)=>x.verified).length,batch_size:50,subject:customContent?.title||"Important FixIt 9ja Update: Stay Informed, Participate and Earn Rewards"});
  if(b.action!=="send"||b.confirmation!=="SEND FIXIT ANNOUNCEMENT")return out({error:"To send, provide action=send and the exact confirmation phrase."},400);
  if(!resend)return out({error:"RESEND_API_KEY is missing."},503);
  const offset=0,batch=pending.slice(0,50);let delivered=0;const failures:string[]=[];
  for(const u of batch){
   const previous=deliveryMap.get(u.id);
   if(previous==="sent"||previous==="sending")continue;
   const {data:reserved,error:reserveError}=await db.rpc("fixit_reserve_email_announcement_delivery",{p_campaign_version:campaignVersion,p_user_id:u.id});
   if(reserveError){failures.push(u.id+": unable to reserve delivery: "+reserveError.message);continue;}
   if(reserved!==true)continue;
   try{await sendOne(u,emailType,customContent,campaignVersion);delivered++;}
   catch(e){const message=e instanceof Error?e.message:String(e);await db.from("fixit_email_announcement_deliveries").update({status:"failed",last_error:message.slice(0,1000),updated_at:new Date().toISOString()}).eq("campaign_version",campaignVersion).eq("user_id",u.id).neq("status","sent");failures.push(u.id+": "+message);}
  }
  return out({success:true,campaign_version:campaignVersion,batch_offset:offset,attempted:batch.length,delivered,failed:failures.length,errors:failures.slice(0,10),next_offset:batch.length>0 && pending.length>batch.length?0:null,remaining_before_batch:pending.length});
 }catch(e){console.error("announcement-broadcast error",e);return out({error:e instanceof Error?e.message:"Broadcast failed."},500);}
});
