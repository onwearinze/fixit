import {useCallback,useEffect,useState} from 'react';
import {supabase} from '../lib/supabase';

type TransferLedgerRow={
 id:string;
 user_id:string;
 related_user_id:string|null;
 points:number;
 event_type:string;
 details:Record<string,unknown>|null;
 created_at:string;
};

type TransferRecord={
 ref:string;
 senderId:string;
 recipientId:string;
 senderPublicId:string;
 recipientPublicId:string;
 amount:number;
 createdAt:string;
 paired:boolean;
};

export function PointsTransferAdmin({flash}:{flash:(s:string)=>void}){
 const [records,setRecords]=useState<TransferRecord[]>([]);
 const [names,setNames]=useState<Record<string,string>>({});
 const [loading,setLoading]=useState(true);
 const [error,setError]=useState('');

 const load=useCallback(async()=>{
  if(!supabase)return;
  setLoading(true);
  setError('');

  const {data,error:queryError}=await supabase
   .from('community_points_ledger')
   .select('id,user_id,related_user_id,points,event_type,details,created_at')
   .in('event_type',['points_transfer_in','points_transfer_out'])
   .order('created_at',{ascending:false})
   .limit(500);

  if(queryError){
   setError(queryError.message);
   setRecords([]);
   setLoading(false);
   return;
  }

  const rows=(data||[]) as TransferLedgerRow[];
  const groups=new Map<string,TransferLedgerRow[]>();

  rows.forEach(row=>{
   const ref=String(row.details?.transfer_ref||'').trim();
   const key=ref||`unpaired:${row.id}`;
   const group=groups.get(key)||[];
   group.push(row);
   groups.set(key,group);
  });

  const output:TransferRecord[]=[];

  groups.forEach((group,key)=>{
   const outgoing=group.find(row=>row.event_type==='points_transfer_out');
   const incoming=group.find(row=>row.event_type==='points_transfer_in');
   const primary=outgoing||incoming;
   if(!primary)return;

   const senderId=outgoing?.user_id||incoming?.related_user_id||'';
   const recipientId=outgoing?.related_user_id||incoming?.user_id||'';

   const senderPublicId=String(
    incoming?.details?.counterparty_public_id||''
   );
   const recipientPublicId=String(
    outgoing?.details?.counterparty_public_id||''
   );

   output.push({
    ref:key.startsWith('unpaired:')?'':key,
    senderId,
    recipientId,
    senderPublicId,
    recipientPublicId,
    amount:Math.abs(Number(outgoing?.points??incoming?.points??0)),
    createdAt:outgoing?.created_at||incoming?.created_at||primary.created_at,
    paired:Boolean(outgoing&&incoming)
   });
  });

  output.sort((a,b)=>new Date(b.createdAt).getTime()-new Date(a.createdAt).getTime());
  setRecords(output);

  const ids=[...new Set(output.flatMap(row=>[row.senderId,row.recipientId]).filter(Boolean))];
  if(ids.length){
   const {data:people,error:peopleError}=await supabase
    .from('profiles')
    .select('id,display_name')
    .in('id',ids);

   if(peopleError){
    flash('Transfer records loaded, but member names could not be loaded: '+peopleError.message);
   }else{
    const map:Record<string,string>={};
    (people||[]).forEach((person:any)=>{
     map[person.id]=person.display_name||'FixIt member';
    });
    setNames(map);
   }
  }else{
   setNames({});
  }

  setLoading(false);
 },[flash]);

 useEffect(()=>{void load()},[load]);

 function memberName(id:string,publicId:string){
  const name=names[id];
  if(name)return name;
  if(publicId)return `FixIt ID ${publicId}`;
  return id?`Member ${id.slice(0,8)}`:'Unknown member';
 }

 return <section className="admin-list">
  <div className="community-section-head">
   <div>
    <h3>All member point transfers</h3>
    <p className="muted">Administrator oversight · Read-only transaction records</p>
   </div>
   <button className="btn btn-outline btn-small" onClick={()=>void load()} disabled={loading}>
    {loading?'Loading…':'Refresh'}
   </button>
  </div>

  {loading&&<p className="muted">Loading transfer records…</p>}
  {error&&<div className="form-note">
   <span>{error}</span>
   <button className="btn btn-outline btn-small" onClick={()=>void load()}>Retry</button>
  </div>}

  {!loading&&!error&&!records.length&&
   <p className="muted">No point transfers have been recorded.</p>
  }

  {!loading&&!error&&records.map((row,index)=>
   <article className="admin-row" key={row.ref||`unpaired-${index}`}>
    <div>
     <b>{memberName(row.senderId,row.senderPublicId)} → {memberName(row.recipientId,row.recipientPublicId)}</b>
     <small>{new Date(row.createdAt).toLocaleString()}</small>
     <small>
      {row.ref?`Reference: ${row.ref}`:'Reference unavailable'}
      {' · '}
      {row.paired?'Matched transfer':'Unpaired ledger entry'}
     </small>
    </div>
    <div className="admin-actions">
     <b>{row.amount.toLocaleString()} points</b>
    </div>
   </article>
  )}
  {!loading&&!error&&records.length>0&&
   <p className="muted">Showing up to 500 transfer ledger entries, grouped by transaction reference.</p>
  }
 </section>;
}
