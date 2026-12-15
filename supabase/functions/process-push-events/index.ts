import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import webpush from "npm:web-push@3.6.7";
const URL=Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CRON_SECRET=Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET")!;
const VAPID_PUBLIC=Deno.env.get("VAPID_PUBLIC_KEY")!;
const VAPID_PRIVATE=Deno.env.get("VAPID_PRIVATE_KEY")!;
const VAPID_SUBJECT=Deno.env.get("VAPID_SUBJECT")||"mailto:noreply@fixit9ja.org";
const db=createClient(URL,SERVICE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"content-type":"application/json"}});
Deno.serve(async(req)=>{
 if(req.method!=="POST")return json({error:"Method not allowed."},405);
 if(!CRON_SECRET||req.headers.get("authorization")!==`Bearer ${CRON_SECRET}`)return json({error:"Unauthorized."},401);
 if(!VAPID_PUBLIC||!VAPID_PRIVATE)return json({error:"Web Push is not configured."},503);
 try{
  const {data:events,error}=await db.from("fixit_push_event_queue").select("id,user_id,title,message,target_url,attempts").eq("status","pending").order("created_at").limit(100);
  if(error)throw error;
  webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC,VAPID_PRIVATE);
  let delivered=0,failed=0,expired=0,empty=0;
  for(const event of events||[]){
   const {data:subs,error:subError}=await db.from("push_subscriptions").select("id,endpoint,p256dh,auth").eq("user_id",event.user_id);
   if(subError)throw subError;
   if(!subs?.length){empty++;await db.from("fixit_push_event_queue").update({status:"failed",attempts:event.attempts+1,last_error:"No active push subscription.",processed_at:new Date().toISOString()}).eq("id",event.id);continue;}
   let sent=false,hadFailure=false,wasExpired=false;
   for(const sub of subs){
    try{await webpush.sendNotification({endpoint:sub.endpoint,keys:{p256dh:sub.p256dh,auth:sub.auth}},JSON.stringify({title:event.title,body:event.message,url:event.target_url,tag:`fixit-event-${event.id}`}));sent=true;}
    catch(err:any){const code=Number(err?.statusCode)||0;if(code===404||code===410){wasExpired=true;await db.from("push_subscriptions").delete().eq("id",sub.id);}else hadFailure=true;}
   }
   const status=sent?"delivered":wasExpired?"expired":"failed";
   await db.from("fixit_push_event_queue").update({status,attempts:event.attempts+1,last_error:sent?null:hadFailure?"One or more push deliveries failed.":"All subscriptions expired.",processed_at:new Date().toISOString()}).eq("id",event.id);
   if(sent)delivered++;else if(wasExpired)expired++;else failed++;
  }
  return json({success:true,processed:(events||[]).length,delivered,failed,expired,no_subscription:empty});
 }catch(error){console.error("push event worker",error);return json({error:error instanceof Error?error.message:"Push event processing failed."},500);}
});
