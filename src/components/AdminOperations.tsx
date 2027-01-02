import {useEffect,useMemo,useState} from 'react';
import {supabase} from '../lib/supabase';
import {fixitPrompt,fixitConfirm,fixitAlert} from '../lib/dialogs';
import type {Need,Profile} from '../types';

type Props={needs:Need[];profile:Profile|null;flash:(s:string)=>void;refresh:()=>void};
const label=(s:string)=>s.replace(/_/g,' ');
export function AdminOperations({needs,profile,flash,refresh}:Props){
 const [query,setQuery]=useState(''),[state,setState]=useState(''),[lga,setLga]=useState(''),[status,setStatus]=useState('all'),[from,setFrom]=useState(''),[to,setTo]=useState('');
 const [selected,setSelected]=useState<string[]>([]),[target,setTarget]=useState('under_review'),[busy,setBusy]=useState(false);
 const [alerts,setAlerts]=useState<any[]>([]),[alertError,setAlertError]=useState('');
 const isAdmin=profile?.role==='admin';
 const states=useMemo(()=>Array.from(new Set(needs.map(n=>n.state).filter(Boolean))).sort(),[needs]);
 const lgas=useMemo(()=>Array.from(new Set(needs.filter(n=>!state||n.state===state).map(n=>n.lga).filter(Boolean))).sort(),[needs,state]);
 const filtered=useMemo(()=>needs.filter(n=>{
  const q=query.trim().toLowerCase();const created=new Date(n.created_at).getTime();
  return (!q||[n.title,n.description,n.community,n.lga,n.state].some(v=>String(v||'').toLowerCase().includes(q)))&&(!state||n.state===state)&&(!lga||n.lga===lga)&&(status==='all'||n.status===status)&&(!from||created>=new Date(from+'T00:00:00').getTime())&&(!to||created<new Date(to+'T23:59:59').getTime());
 }),[needs,query,state,lga,status,from,to]);
 useEffect(()=>{if(!isAdmin||!supabase)return;let live=true;supabase.from('admin_security_alerts').select('*').order('created_at',{ascending:false}).limit(50).then(({data,error})=>{if(!live)return;if(error)setAlertError(error.message);else setAlerts(data||[])});return()=>{live=false}},[isAdmin]);
 function toggle(id:string){setSelected(s=>s.includes(id)?s.filter(x=>x!==id):[...s,id])}
 async function bulkUpdate(){if(!supabase||!isAdmin||!selected.length)return;if(!await fixitConfirm(`Change ${selected.length} selected report(s) to “${label(target)}”?`))return;setBusy(true);let ok=0;const failed:string[]=[];for(const id of selected){const patch:any={status:target};if(target==='verified'){patch.verification_score=85;patch.verified_at=new Date().toISOString();patch.verified_by=profile!.id}else if(target==='rejected'){patch.verification_score=0;patch.verified_at=null;patch.verified_by=null}const {error}=await supabase.from('needs').update(patch).eq('id',id);if(error)failed.push(id);else ok++}setBusy(false);setSelected([]);flash(`${ok} report(s) updated.${failed.length?` ${failed.length} failed; review permissions and retry.`:''}`);refresh()}
 async function resolveAlert(id:string){if(!supabase||!isAdmin)return;const reviewedAt=new Date().toISOString();const {error}=await supabase.from('admin_security_alerts').update({status:'reviewed',reviewed_at:reviewedAt,reviewed_by:profile!.id}).eq('id',id).eq('status','open');if(error)flash('Could not mark alert reviewed: '+error.message);else setAlerts(a=>a.map(x=>x.id===id?{...x,status:'reviewed',reviewed_at:reviewedAt,reviewed_by:profile!.id}:x))}
 async function deleteReport(n:Need){
  if(!supabase||!isAdmin||busy)return;
  if(!await fixitConfirm(`Permanently delete “${n.title}” and its votes, challenges and milestones? Reports linked to interventions or government referrals cannot be deleted.`))return;
  const reason=await fixitPrompt('Add an optional reason for deleting this report.', '', {title:'Delete report',label:'Reason (optional)',multiline:true})||null;
  setBusy(true);
  const {data,error}=await supabase.rpc('delete_need_admin',{p_need_id:n.id,p_reason:reason});
  setBusy(false);
  if(error){flash('Report deletion failed: '+error.message);return;}
  flash(data?.message||'Report deleted.');
  setSelected(s=>s.filter(id=>id!==n.id));
  refresh();
 }
 if(!profile||!['admin','verifier','moderator'].includes(profile.role))return null;
 return <>
  <section className="admin-list admin-ops"><h3>Report operations and filters</h3>
   <div className="admin-filter-grid"><label>Search reports<input value={query} onChange={e=>setQuery(e.target.value)} placeholder="Title, description or locality"/></label><label>State<select value={state} onChange={e=>{setState(e.target.value);setLga('')}}><option value="">All states</option>{states.map(x=><option key={x}>{x}</option>)}</select></label><label>LGA<select value={lga} onChange={e=>setLga(e.target.value)}><option value="">All LGAs</option>{lgas.map(x=><option key={x}>{x}</option>)}</select></label><label>Status<select value={status} onChange={e=>setStatus(e.target.value)}><option value="all">All statuses</option>{['submitted','under_review','verified','verified_qualified','rejected'].map(x=><option key={x} value={x}>{label(x)}</option>)}</select></label><div className="fixit-date-form-field"><span>From date</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose the earliest report date to include.',from,{title:'Filter from date',label:'From date',inputType:'date',max:to||undefined});if(value!==null)setFrom(value)}}>{from?new Date(`${from}T12:00:00`).toLocaleDateString():'Choose date'}</button></div><div className="fixit-date-form-field"><span>To date</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose the latest report date to include.',to,{title:'Filter to date',label:'To date',inputType:'date',min:from||undefined});if(value!==null)setTo(value)}}>{to?new Date(`${to}T12:00:00`).toLocaleDateString():'Choose date'}</button></div></div>
   <div className="admin-ops-stats"><span><b>{filtered.length}</b> matching</span><span><b>{filtered.filter(n=>n.status==='submitted'||n.status==='under_review').length}</b> awaiting review</span><span><b>{filtered.filter(n=>n.status==='verified'||n.status==='verified_qualified').length}</b> verified</span><span><b>{filtered.reduce((a,n)=>a+(n.support_count||0),0).toLocaleString()}</b> support votes</span></div>
   {isAdmin&&<div className="bulk-toolbar"><label><input type="checkbox" checked={filtered.length>0&&filtered.every(n=>selected.includes(n.id))} onChange={e=>setSelected(e.target.checked?Array.from(new Set([...selected,...filtered.map(n=>n.id)])):selected.filter(id=>!filtered.some(n=>n.id===id)))}/> Select all filtered</label><select value={target} onChange={e=>setTarget(e.target.value)}><option value="under_review">Under review</option><option value="verified">Verified</option><option value="rejected">Rejected</option></select><button disabled={!selected.length||busy} onClick={()=>void bulkUpdate()}>{busy?'Updating…':`Apply to ${selected.length} selected`}</button></div>}
   {filtered.map(n=><div className="admin-row" key={n.id}>{isAdmin&&<input aria-label={`Select ${n.title}`} type="checkbox" checked={selected.includes(n.id)} onChange={()=>toggle(n.id)}/>}<div className="admin-op-report"><b>{n.title}</b><small>{n.community?`${n.community}, `:'LGA-wide · '}{n.lga}, {n.state} · {label(n.status)} · {new Date(n.created_at).toLocaleDateString()}</small></div><span className="admin-op-support">{n.support_count||0} support</span>{isAdmin&&<button className="btn btn-outline btn-small" disabled={busy} onClick={()=>void deleteReport(n)}>{busy?'Deleting…':'Delete report'}</button>}</div>)}
   {!filtered.length&&<p className="muted">No reports match these filters.</p>}
  </section>
  {isAdmin&&<section className="admin-list"><h3>Security and suspicious-activity alerts</h3>{alertError&&<p className="muted">Alerts could not be loaded: {alertError}</p>}{alerts.map(a=><div className="admin-row" key={a.id}><div><b>{label(String(a.alert_type||a.event_type||'Security alert'))}</b><small>{typeof a.details==='string'?a.details:JSON.stringify(a.details||a.description||{})}</small><small>{new Date(a.created_at).toLocaleString()} · {label(String(a.status||'open'))}</small></div>{a.status==='open'&&<div className="admin-actions"><button onClick={()=>void resolveAlert(a.id)}>Mark reviewed</button></div>}</div>)}{!alerts.length&&!alertError&&<p className="muted">No security alerts recorded.</p>}</section>}
 </>;
}
