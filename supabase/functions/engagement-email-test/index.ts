import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
const URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const CRON = Deno.env.get("FIXIT_ENGAGEMENT_CRON_SECRET");
const RESEND = Deno.env.get("RESEND_API_KEY");
const TARGET_EMAIL = "chinoandtara@gmail.com";
const db = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const html = (title: string, body: string) => `<div style="margin:0;background:#f3f6f1;padding:24px 10px;font-family:Arial,sans-serif;color:#203128"><div style="max-width:600px;margin:0 auto;background:#fff;border:1px solid #e4eadf;border-radius:14px;overflow:hidden"><div style="background:#176b43;padding:22px 20px;text-align:center"><img src="https://fixit9ja.org/fixit-logo.png" width="76" height="76" alt="FixIt 9ja" style="display:block;width:76px;height:76px;object-fit:contain;margin:0 auto 9px"><div style="font-size:23px;font-weight:800;color:#fff">Let's FixIt, 9ja.</div><div style="height:4px;width:74px;background:#f28c28;margin:14px auto 0;border-radius:4px"></div></div><div style="padding:26px 24px"><h2 style="color:#173d2a">${title}</h2>${body}<div style="margin-top:30px;padding-top:18px;border-top:1px solid #e7ece5;text-align:center"><div style="font-size:12px;font-weight:700;color:#176b43">Help bring development to the community where you live.</div><div style="font-size:10px;color:#879188;margin-top:14px">Test message sent only to the FixIt administrator. No action is required.</div></div></div></div></div>`;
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
