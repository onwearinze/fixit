import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
const URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CRON = Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET");
const RESEND = Deno.env.get("RESEND_API_KEY");
const TARGET_EMAIL = "chinoandtara@gmail.com";
const db = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const html = (title: string, body: string) => `<div style="font-family:Arial,sans-serif;background:#f5f7f4;padding:28px 12px;color:#1d2a22"><div style="max-width:600px;margin:auto;background:#fff;border-radius:14px;padding:28px"><div style="font-weight:700;color:#167348;font-size:20px">FixIt 9ja</div><h2>${title}</h2>${body}<p style="margin-top:28px">9ja is home, let's FixIt.<br><strong>FixIt 9ja</strong></p><hr style="border:0;border-top:1px solid #e5e9e5;margin:24px 0"><small style="color:#66736a">Test message sent only to the FixIt administrator. No action is required.</small></div></div>`;
Deno.serve(async (req: Request) => {
 try {
 if (req.method !== "POST") return new Response("Method not allowed",{status:405});
 const authHeader=req.headers.get("authorization") ?? ""; const token=authHeader.toLowerCase().startsWith("bearer ")?authHeader.slice(7).trim():authHeader.trim();
 if (!CRON || token!==CRON) return Response.json({error:"Unauthorized"},{status:401});
 if (!RESEND) return Response.json({error:"RESEND_API_KEY missing"},{status:500});
 const {data:users,error}=await db.auth.admin.listUsers({page:1,perPage:1000});
 if(error) return Response.json({error:error.message},{status:500});
 const user=users.users.find((u:any)=>u.email?.toLowerCase()===TARGET_EMAIL);
 if(!user?.email) return Response.json({error:"Test account not found"},{status:404});
 const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(SERVICE),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
 const signed=await crypto.subtle.sign("HMAC",key,new TextEncoder().encode("fixit-engagement-unsubscribe:"+user.id));
 const sig=btoa(String.fromCharCode(...new Uint8Array(signed))).split("+").join("-").split("/").join("_").replace(/=+$/g,"");
 const unsubscribe="https://ebfjtsswpxlgciozllsg.supabase.co/functions/v1/engagement-emails?unsubscribe="+user.id+"&sig="+encodeURIComponent(sig);
 const message=html("Test your email preferences",'<p>Hello,</p><p>This is a FixIt 9ja test of your email preference controls.</p><p>Use the link below to unsubscribe from locality and weekly participation reminders.</p><p><a href="'+unsubscribe+'">Unsubscribe from participation reminders</a></p><p>Account security and inactivity warnings are separate and may still be sent.</p><p>If you do not click the link, no preference will change.</p>');
 const response=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+RESEND,"Content-Type":"application/json"},body:JSON.stringify({from:"FixIt 9ja <noreply@fixit9ja.org>",to:[user.email],subject:"[TEST] FixIt 9ja email preferences and unsubscribe",html:message})});
 const payload=await response.json().catch(()=>({}));
 return Response.json({success:response.ok,recipient:user.email,status:response.status,message_id:payload.id??null,error:response.ok?null:payload,account_changed:false,unsubscribe_state_changed:false,deletion_executed:false});
 } catch (e) { console.error("test handler failure", e); return Response.json({error:String(e)}, {status:500}); }
});
