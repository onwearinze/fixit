import {useEffect,useState} from 'react';
import {supabase} from '../lib/supabase';

type Preview={total_registered_with_email:number;eligible_opted_in:number;opted_out_or_disabled:number;already_sent:number;remaining_to_send:number;unverified_eligible:number;verified_eligible:number};
export function EmailAnnouncementAdmin({flash}:{flash:(message:string)=>void}){
 const [preview,setPreview]=useState<Preview|null>(null),[loading,setLoading]=useState(false),[sending,setSending]=useState(false),[result,setResult]=useState('');
 const [diagnosing,setDiagnosing]=useState(false);
 const [diagnostic,setDiagnostic]=useState<any>(null);

 async function checkEmailService(){
  if(!supabase||diagnosing)return;
  setDiagnosing(true);
  setDiagnostic(null);
  try{
   const {data,error}=await supabase.functions.invoke(
    'announcement-broadcast',
    {body:{action:'diagnose'}}
   );
   if(error)throw error;
   if(!data)throw new Error('No diagnostic response received.');
   setDiagnostic(data);
  }catch(e){
   const message=e instanceof Error?e.message:String(e);
   setDiagnostic({success:false,error:message});
  }finally{
   setDiagnosing(false);
  }
 }
 async function loadPreview(){if(!supabase)return;setLoading(true);const {data,error}=await supabase.functions.invoke('announcement-broadcast',{body:{action:'preview'}});setLoading(false);if(error){flash('Email announcement preview failed: '+error.message);return}if(data?.error){flash(data.error);return}setPreview(data as Preview);}
 useEffect(()=>{void loadPreview()},[]);
 async function send(){if(!supabase||sending)return;const count=preview?.remaining_to_send||0;if(!count){flash('There are no eligible recipients remaining.');return;}if(!window.confirm('Send the FixIt 9ja service announcement to '+count+' users who have enabled participation emails? Existing opt-outs will be excluded. This cannot be recalled.'))return;
  setSending(true);setResult('Starting secure email broadcast…');let total=0,failed=0,calls=0;
  try{while(calls<100){calls++;const {data,error}=await supabase.functions.invoke('announcement-broadcast',{body:{action:'send',confirmation:'SEND FIXIT ANNOUNCEMENT'}});if(error)throw error;if(data?.error)throw new Error(data.error);total+=Number(data.delivered||0);failed+=Number(data.failed||0);setResult('Sent '+total+' email(s); '+failed+' failed so far.');if(data.next_offset===null||data.next_offset===undefined)break;if(Number(data.delivered||0)===0)break;}
   await loadPreview();setResult('Broadcast run finished. '+total+' email(s) accepted by the email provider; '+failed+' failed. Check the remaining count before retrying.');flash('Service announcement run completed: '+total+' sent, '+failed+' failed.');
  }catch(e){const message=e instanceof Error?e.message:String(e);setResult('Broadcast stopped: '+message);flash('Email broadcast stopped: '+message);await loadPreview();}finally{setSending(false);}
 }
 return <section className="admin-list"><h3>Service email announcement</h3><p className="muted">Send the FixIt 9ja service announcement by email. Only users whose participation-email setting is enabled and who have not unsubscribed are eligible. Each recipient receives status-specific locality guidance.</p>
  {loading&&!preview&&<p className="muted">Checking recipient eligibility…</p>}
  {preview&&<div className="admin-summary"><div className="admin-row"><div><small>Eligible recipients</small><b>{preview.eligible_opted_in.toLocaleString()}</b></div></div><div className="admin-row"><div><small>Opted out / disabled</small><b>{preview.opted_out_or_disabled.toLocaleString()}</b></div></div><div className="admin-row"><div><small>Already sent</small><b>{preview.already_sent.toLocaleString()}</b></div></div><div className="admin-row"><div><small>Remaining</small><b>{preview.remaining_to_send.toLocaleString()}</b></div></div></div>}
  {preview&&<p className="muted">Eligible recipients: {preview.unverified_eligible.toLocaleString()} not yet locality verified and {preview.verified_eligible.toLocaleString()} locality verified. Opted-out accounts are excluded. The broadcast is sent in batches of 50 and already-sent recipients are skipped.</p>}
  <div className="form-actions">
   <button className="btn btn-outline" disabled={diagnosing||sending} onClick={()=>void checkEmailService()}>{diagnosing?'Checking email service…':'Check email service'}</button>
   <button className="btn btn-outline" disabled={loading||sending} onClick={()=>void loadPreview()}>Refresh recipient count</button>
   <button className="btn btn-primary" disabled={!preview||!preview.remaining_to_send||loading||sending} onClick={()=>void send()}>{sending?'Sending…':'Send service announcement'}</button>
  </div>
  {diagnostic&&<div className="form-note" role="status">
   <b>Email service diagnostic</b>
   <p>API key configured: {diagnostic.api_key_configured?'Yes':'No'}</p>
   <p>Resend API reachable: {diagnostic.resend_api_reachable?'Yes':'No'}</p>
   <p>Sending domain: {diagnostic.sender_domain_status||'Not checked'}</p>
   <p>Domain verified: {diagnostic.sender_domain_verified?'Yes':'No'}</p>
   {diagnostic.error&&<p>Error: {diagnostic.error}</p>}
  </div>}
  {result&&<p className="form-note" role="status">{result}</p>}
 </section>;
}
