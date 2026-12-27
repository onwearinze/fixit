import {useCallback,useEffect,useState} from 'react';
import {Award,ArrowLeftRight,BadgeCheck,CheckCircle2,ChevronDown,ChevronUp,Clock3,Copy,Gift,Info,Layers3,Share2,ShieldAlert,Users} from 'lucide-react';
import {supabase} from '../lib/supabase';

type LedgerRow={id:string;points:number;event_type:string;details:Record<string,unknown>|null;created_at:string};
type Notice={id:string;title:string;message:string;created_at:string;read_at:string|null};
type ReferralSummary={referral_code:string;total_referred:number;qualified:number;pending:number;lost:number;qualified_points:number};
const number=(value:number)=>Number(value||0).toLocaleString();

type EarnedBadgeRow={badge:string;tier:number;awarded_at:string;qualifying_points_at_award:number};
const FIXIT_BADGES=[
 {badge:'Beginner',tier:1,threshold:'1 qualifying point',detail:'Your first qualifying achievement.',image:'/assets/badges/Badge_1_Beginner_Wooden.png'},
 {badge:'Contributor',tier:2,threshold:'1,000 qualifying points',detail:'Recognising consistent community contribution.',image:'/assets/badges/Badge_2_Contributor_Bronze.png'},
 {badge:'Community Advocate',tier:3,threshold:'10,000 qualifying points',detail:'Recognising meaningful civic participation.',image:'/assets/badges/Badge_3_Community_Advocate_Silver.png'},
 {badge:'Change Maker',tier:4,threshold:'100,000 qualifying points',detail:'Recognising substantial community impact.',image:'/assets/badges/Badge_4_Change_Maker_Gold.png'},
 {badge:'Community Champion',tier:5,threshold:'1,000,000 qualifying points',detail:'Recognising exceptional contribution.',image:'/assets/badges/Badge_5_Community_Champion_Platinum.png'},
 {badge:'Ruby',tier:6,threshold:'10,000,000 qualifying points',detail:'A rare high-achievement distinction.',image:'/assets/badges/Badge_6_Ruby.png'},
 {badge:'Diamond',tier:7,threshold:'10,000,000 points + 30 state-wide #1 appearances',detail:'A rare distinction requiring verified daily leaderboard history.',image:'/assets/badges/Badge_7_Diamond.png'}
] as const;
const BADGE_ART:Record<string,string>={
 Beginner:FIXIT_BADGES[0].image,
 Contributor:FIXIT_BADGES[1].image,
 'Community Advocate':FIXIT_BADGES[2].image,
 'Change Maker':FIXIT_BADGES[3].image,
 'Community Champion':FIXIT_BADGES[4].image,
 Ruby:FIXIT_BADGES[5].image,
 Diamond:FIXIT_BADGES[6].image
};

function CommunityBadgeCollection({userId,localityVerified,flash}:{userId:string;localityVerified:boolean;flash:(s:string)=>void}){
 const [earned,setEarned]=useState<EarnedBadgeRow[]>([]);
 const [loading,setLoading]=useState(true),[loadError,setLoadError]=useState(false);
 useEffect(()=>{
  let active=true;
  async function load(){
   if(!supabase){if(active)setLoading(false);return}
   const {data,error}=await supabase.from('community_badges_earned')
    .select('badge,tier,awarded_at,qualifying_points_at_award')
    .eq('user_id',userId).order('tier',{ascending:true});
   if(!active)return;
   if(error)flash('Your achievement badges could not be loaded. Please try again later.');
   else setEarned((data||[]) as EarnedBadgeRow[]);
   setLoading(false);
  }
  void load();
  return()=>{active=false};
 },[userId,flash]);
 const earnedByName=new Map(earned.map(item=>[item.badge,item]));
 return <section className="fixit-badge-collection" aria-labelledby="fixit-badges-title">
  <div className="fixit-badge-heading"><div><span className="eyebrow">YOUR ACHIEVEMENTS</span><h3 id="fixit-badges-title">FixIt achievement badges</h3><p>Seven permanent recognition tiers. Every badge remains yours once earned.</p></div><span className="fixit-badge-count">{earned.length}/7 earned</span></div>
  {!localityVerified&&earned.length===0&&<p className="fixit-badge-guidance">Complete locality verification to become eligible for achievement badges.</p>}
  {localityVerified&&earned.length===0&&!loading&&!loadError&&<p className="fixit-badge-guidance">Your first badge awaits. Earn qualifying points through verified FixIt participation.</p>}
  {loadError&&<p className="fixit-badge-guidance">Your badge collection is temporarily unavailable.</p>}
  <div className="fixit-badge-grid">
   {FIXIT_BADGES.map(item=>{
    const record=earnedByName.get(item.badge);
    return <article className={`fixit-badge-card ${record?'is-earned':'is-locked'}`} key={item.badge}>
     <div className="fixit-badge-art"><img src={item.image} alt={`${item.badge} achievement badge`} loading="lazy"/></div>
     <div className="fixit-badge-card-copy"><b>{item.badge}</b><span>{record?'Earned permanently':'Locked'}</span><small>{record?`Earned ${new Date(record.awarded_at).toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'})}`:item.threshold}</small></div>
    </article>
   })
   }
  </div>
  {loading&&<p className="fixit-badge-loading">Loading your badge collection…</p>}
 </section>
}

export function CommunityProfile({userId,localityVerified,flash}:{userId:string;localityVerified:boolean;flash:(s:string)=>void}){
 const [total,setTotal]=useState(0),[balance,setBalance]=useState(0),[qualifying,setQualifying]=useState(0),[lockedQualifying,setLockedQualifying]=useState(0),[transferred,setTransferred]=useState(0),[publicId,setPublicId]=useState(''),[ledger,setLedger]=useState<LedgerRow[]>([]),[transfers,setTransfers]=useState<LedgerRow[]>([]),[notices,setNotices]=useState<Notice[]>([]),[busy,setBusy]=useState(true);
 const [referrals,setReferrals]=useState<ReferralSummary|null>(null),[showPoints,setShowPoints]=useState(true),[showReferrals,setShowReferrals]=useState(true);
 const [showToken,setShowToken]=useState(true),[showProfileRewards,setShowProfileRewards]=useState(true),[showPublicId,setShowPublicId]=useState(true),[transfersEnabled,setTransfersEnabled]=useState(false),[recipientId,setRecipientId]=useState(''),[transferAmount,setTransferAmount]=useState(''),[transferBusy,setTransferBusy]=useState(false),[transferRequestId,setTransferRequestId]=useState(()=>{try{return window.sessionStorage.getItem('fixit-points-transfer-request')||''}catch{return ''}});
 const load=useCallback(async()=>{if(!supabase)return;setBusy(true);const [{data:summary,error:pErr},{data:refSummary,error:rErr},{data:ns,error:nErr},{data:flags},{data:transferRows,error:tErr}]=await Promise.all([supabase.rpc('get_my_reward_summary'),supabase.rpc('get_my_referral_summary'),supabase.from('community_notifications').select('id,title,message,created_at,read_at').eq('user_id',userId).is('read_at',null).order('created_at',{ascending:false}).limit(12),supabase.from('fixit_feature_flags').select('key,enabled'),supabase.from('community_points_ledger').select('id,points,event_type,details,created_at').eq('user_id',userId).in('event_type',['points_transfer_in','points_transfer_out']).order('created_at',{ascending:false}).limit(30)]);if(pErr)flash(pErr.message);else{const p=Array.isArray(summary)?summary[0]:summary;if(p){const earned=Number(p.earned_points)||0;const received=Number(p.transferred_points)||0;setTotal(earned+received);setBalance(Number(p.points_balance)||0);setQualifying(Number(p.unlocked_qualifying_points??(localityVerified?p.qualifying_points:0))||0);setLockedQualifying(Number(p.locked_qualifying_points??(localityVerified?0:p.qualifying_points))||0);setTransferred(received);setPublicId(p.public_id||'');setLedger((p.recent||[]).map((row:Omit<LedgerRow,'id'> & {id?:string})=>({...row,id:row.id||`${row.created_at}:${row.event_type}:${row.points}`})))}}if(rErr)flash(rErr.message);else if(refSummary)setReferrals((Array.isArray(refSummary)?refSummary[0]:refSummary) as ReferralSummary);if(nErr)flash(nErr.message);else setNotices((ns||[]) as Notice[]);if(tErr)flash(tErr.message);else setTransfers((transferRows||[]) as LedgerRow[]);const f=flags||[];setShowProfileRewards(f.find((x:any)=>x.key==='rewards_profile_enabled')?.enabled!==false);setShowToken(f.find((x:any)=>x.key==='fix_token_display_enabled')?.enabled!==false);setShowPublicId(f.find((x:any)=>x.key==='public_id_enabled')?.enabled!==false);setTransfersEnabled(localityVerified&&f.find((x:any)=>x.key==='points_transfers_enabled')?.enabled===true&&f.find((x:any)=>x.key==='public_id_enabled')?.enabled===true&&!f.find((x:any)=>x.key==='rewards_emergency_stop')?.enabled);setBusy(false)},[userId,localityVerified,flash]);
 useEffect(()=>{void load()},[load]);
 async function copyText(value:string,message:string){try{await navigator.clipboard.writeText(value);flash(message)}catch{flash('Could not copy. Please select and copy the text manually.')}}
 async function shareReferral(){if(!referrals?.referral_code)return;const url=`https://fixit9ja.org/?ref=${encodeURIComponent(referrals.referral_code)}`;const text=`Join FixIt 9ja and help make community needs visible. Use my referral link: ${url}`;try{if(navigator.share)await navigator.share({title:'Join FixIt 9ja',text,url});else await copyText(url,'Referral link copied.')}catch(error){if(error instanceof Error&&error.name!=='AbortError')flash('Sharing is unavailable on this device. You can copy your referral link instead.')}}
 async function markRead(){if(!supabase||!notices.length)return;const {error}=await supabase.rpc('mark_my_notifications_read');if(error)flash(error.message);else setNotices([])}
 async function transferPoints(){if(!supabase||transferBusy)return;const amount=Number(transferAmount);if(!recipientId.trim()||!Number.isInteger(amount)||amount<1){flash('Enter a valid FixIt ID and whole-number points amount.');return}if(!window.confirm(`Transfer ${amount.toLocaleString()} points to FixIt ID ${recipientId.trim().toUpperCase()}? This internal transfer cannot be reversed automatically.`))return;setTransferBusy(true);const requestId=transferRequestId||crypto.randomUUID();setTransferRequestId(requestId);try{window.sessionStorage.setItem('fixit-points-transfer-request',requestId)}catch{}const {data,error}=await supabase.rpc('transfer_fixit_points',{p_recipient_public_id:recipientId.trim().toUpperCase(),p_points:amount,p_request_id:requestId});setTransferBusy(false);if(error){flash(error.message);void supabase.rpc('record_failed_points_transfer_notification',{p_reason:'Your attempted points transfer could not be completed. No points were moved.'});}else{flash(data?.message||'Points transferred.');setRecipientId('');setTransferAmount('');setTransferRequestId('');try{window.sessionStorage.removeItem('fixit-points-transfer-request')}catch{}await load()}}
 const referralLink=referrals?`https://fixit9ja.org/?ref=${encodeURIComponent(referrals.referral_code)}`:'';
 return <section className="community-profile">
  <CommunityBadgeCollection userId={userId} localityVerified={localityVerified} flash={flash}/>
  {showProfileRewards&&<>
   <div className="profile-metrics-grid">
    <article className="profile-metric-card reward-metric">
     <button className="profile-metric-toggle" onClick={()=>setShowPoints(v=>!v)} aria-expanded={showPoints}>
      <span className="profile-metric-icon orange"><Award size={23}/></span><span className="profile-metric-copy"><b>Total reward points <Info size={13}/></b><strong>{busy?'…':number(total)} pts</strong></span>{showPoints?<ChevronUp size={19}/>:<ChevronDown size={19}/>}
     </button>
     {showPoints&&<div className="profile-breakdown">
      <div><Layers3/><span><b>Total points earned</b><small>Net points earned through activities, including referrals.</small></span><strong>{number(total-transferred)} pts</strong></div>
      <div><BadgeCheck/><span><b>Unlocked qualifying points</b><small>Verified members can use these towards eligible rewards.</small></span><strong>{number(qualifying)} pts</strong></div>{lockedQualifying>0&&<div><Info/><span><b>Locked qualifying points</b><small>Complete locality verification to unlock these points. They are retained, not forfeited.</small></span><strong>{number(lockedQualifying)} pts</strong></div>}
      <div><ArrowLeftRight/><span><b>Points received via transfer</b><small>Points received from other FixIt members.</small></span><strong>{number(transferred)} pts</strong></div>
      <small className="profile-balance-note">Current points balance: <b>{number(balance)} pts</b></small>{!localityVerified&&<div className="form-note"><span>Your qualifying points remain safely recorded but locked. Complete locality verification to unlock them, transfer points or qualify for future FixIt Token conversion.</span></div>}
     </div>}
    </article>
    <article className="profile-metric-card referral-metric">
     <button className="profile-metric-toggle" onClick={()=>setShowReferrals(v=>!v)} aria-expanded={showReferrals}>
      <span className="profile-metric-icon orange"><Users size={23}/></span><span className="profile-metric-copy"><b>Total users referred <Info size={13}/></b><strong>{busy?'…':number(referrals?.total_referred||0)} users</strong></span>{showReferrals?<ChevronUp size={19}/>:<ChevronDown size={19}/>}
     </button>
     {showReferrals&&<div className="profile-breakdown referral-breakdown">
      <div><CheckCircle2/><span><b>Qualified referrals</b><small>Reached LGA or Community verification. Each earns 3 permanent points.</small></span><strong>{number(referrals?.qualified||0)}</strong></div>
      <div><Clock3/><span><b>Pending referrals</b><small>Have not yet achieved either qualifying verification level.</small></span><strong>{number(referrals?.pending||0)}</strong></div>
      <div><ShieldAlert/><span><b>Lost referrals</b><small>Rewards revoked by an administrator after a fraud review.</small></span><strong>{number(referrals?.lost||0)}</strong></div>
      <div className="referral-points-earned"><span>Qualified referral points earned</span><b>{number(referrals?.qualified_points||0)} pts</b></div><p className="referral-permanence-note">Deleting an account or later losing locality verification does not make a qualified referral lost.</p>
     </div>}
    </article>
   </div>
   {referrals&&<div className="referral-invite-card">
    <div className="referral-invite-heading"><span className="profile-metric-icon green"><Gift size={22}/></span><div><h3>Invite friends and earn rewards</h3><p>Earn <b>3 qualified reward points</b> for every referred user who completes LGA or Community verification.</p></div></div>
    <div className="referral-share-fields">
     <div><label>Your referral code</label><div className="referral-copy-field"><b>{referrals.referral_code}</b><button aria-label="Copy referral code" onClick={()=>void copyText(referrals.referral_code,'Referral code copied.')}><Copy size={17}/></button></div></div>
     <div><label>Your referral link</label><div className="referral-copy-field"><span>{referralLink}</span><button aria-label="Copy referral link" onClick={()=>void copyText(referralLink,'Referral link copied.')}><Copy size={17}/></button></div></div>
    </div>
    <div className="referral-actions"><button className="btn btn-primary" onClick={()=>void shareReferral()}><Share2 size={15}/> Share referral link</button><button className="btn btn-outline" onClick={()=>void copyText(referralLink,'Referral link copied.')}><Copy size={15}/> Copy link</button></div>
   </div>}
   {!localityVerified&&<div className="community-ledger points-transfer"><h3>Point transfers locked</h3><p className="muted">Locality verification is required before you can transfer points. Your existing points remain in your account.</p></div>}
   {publicId&&showPublicId&&<div className="public-id-card"><div><small>YOUR PUBLIC FIXIT ID</small><b>{publicId}</b><p>Share this ID to receive internal points. It does not reveal your email, phone number or account ID.</p></div><button className="btn btn-outline btn-small" onClick={()=>void copyText(publicId,'FixIt ID copied.')}>Copy ID</button></div>}
   {localityVerified&&transfersEnabled&&<div className="community-ledger points-transfer"><h3>Transfer points to another member</h3><p className="muted">Internal FixIt points transfer only. No blockchain, cash value or external wallet is involved.</p><label>Recipient's FixIt ID<input value={recipientId} onChange={e=>{setRecipientId(e.target.value.toUpperCase().slice(0,16));setTransferRequestId('');try{window.sessionStorage.removeItem('fixit-points-transfer-request')}catch{}}} placeholder="16-character FixIt ID" maxLength={16}/></label><label>Points to transfer<input type="number" min="1" max="100000" step="1" value={transferAmount} onChange={e=>{setTransferAmount(e.target.value);setTransferRequestId('');try{window.sessionStorage.removeItem('fixit-points-transfer-request')}catch{}}} placeholder="Enter points"/></label><button className="btn btn-primary btn-small" disabled={transferBusy} onClick={()=>void transferPoints()}>{transferBusy?'Transferring…':'Transfer points'}</button></div>}
   {transfers.length>0&&<div className="community-ledger"><h3>My transfer history</h3>{transfers.map(x=><div className="community-ledger-row" key={x.id}><span>{x.event_type==='points_transfer_in'?'Received':'Sent'} {Math.abs(x.points).toLocaleString()} points · {x.details?.counterparty_public_id?`FixIt ID ${String(x.details.counterparty_public_id)}`:'Member'}<small className="transfer-time">{new Date(x.created_at).toLocaleString()} · Ref {String(x.details?.transfer_ref||'').slice(0,8)}</small></span><b className={x.points<0?'negative':''}>{x.points>0?'+':''}{x.points}</b></div>)}</div>}
  </>}
  {showToken&&<div className="community-token-card"><div><small>FUTURE DIGITAL REWARD</small><b>FixIt Token</b><span>Balance · 0</span><p>{localityVerified?'Displayed for information only. Not currently issued, transferable or redeemable. No ticker or monetary value is assigned.':'Locality verification will be required to qualify for any future FixIt Token conversion. Your qualifying points remain locked until verification.'}</p></div><button className="btn btn-outline btn-small" disabled title="Wallet connection is not yet available">Connect wallet · Coming later</button></div>}
  <div className="community-notifications"><div className="community-section-head"><h3>Notifications</h3><button onClick={()=>void markRead()} disabled={!notices.length}>Mark all read</button></div>{notices.length?notices.map(n=><article className="community-notice" key={n.id}><b>{n.title}</b><p>{n.message}</p><small>{new Date(n.created_at).toLocaleString()}</small></article>):<p className="muted">{busy?'Loading notifications…':'You have no notifications yet.'}</p>}</div>
  <div className="community-ledger"><h3>Recent points activity</h3>{ledger.length?ledger.slice(0,16).map(x=><div className="community-ledger-row" key={x.id}><span>{String(x.event_type).replace(/_/g,' ')}{(x.event_type==='points_transfer_in'||x.event_type==='points_transfer_out')&&x.details?.transfer_ref?` · Ref ${String(x.details.transfer_ref).slice(0,8)}`:''}</span><b className={x.points<0?'negative':''}>{x.points>0?'+':''}{x.points}</b></div>):<p className="muted">{busy?'Loading activity…':'Your points activity will appear here.'}</p>}</div>
 </section>
}

export function PublicBadge({userId}:{userId:string}){
 const [badge,setBadge]=useState('');
 useEffect(()=>{
  let active=true;
  const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
  if(!supabase||!uuid.test(userId||'')){setBadge('');return()=>{active=false}}
  supabase.from('community_member_reputation').select('badge').eq('user_id',userId).maybeSingle().then(({data})=>{if(active)setBadge(data?.badge||'')});
  return()=>{active=false}
 },[userId]);
 if(!badge||badge==='New Contributor')return null;
 const image=BADGE_ART[badge];
 return <span className="community-badge public-community-badge">{image&&<img src={image} alt="" loading="lazy"/>}<span>{badge}</span></span>
}

export function ReportStatusHistory({reportId}:{reportId:string}){const [rows,setRows]=useState<any[]>([]);useEffect(()=>{let active=true;if(!supabase)return;supabase.from('report_status_history').select('id,old_status,new_status,note,created_at').eq('report_id',reportId).order('created_at',{ascending:false}).limit(12).then(({data})=>{if(active)setRows(data||[])});return()=>{active=false}},[reportId]);return <section className="report-history"><h3>Report status history</h3>{rows.length?rows.map(r=><div className="report-history-row" key={r.id}><span className="history-dot"/><div><b>{String(r.new_status||'updated').replace(/_/g,' ')}</b>{r.note&&<p>{r.note}</p>}<small>{new Date(r.created_at).toLocaleString()}</small></div></div>):<p className="muted">No status changes have been recorded yet.</p>}</section>}

export function ReferralAdminQueue({flash}:{flash:(s:string)=>void}){
 const [rows,setRows]=useState<any[]>([]),[busy,setBusy]=useState(''),[loading,setLoading]=useState(true);
 const load=useCallback(async()=>{if(!supabase)return;setLoading(true);const {data,error}=await supabase.rpc('admin_list_referrals',{p_limit:150});if(error)flash(error.message);else setRows(Array.isArray(data)?data:[]);setLoading(false)},[flash]);
 useEffect(()=>{void load()},[load]);
 async function revoke(row:any){if(!supabase||busy)return;const reason=window.prompt('Provide the evidence-based reason for suspected referral fraud (20–500 characters).');if(!reason)return;if(reason.trim().length<20||reason.trim().length>500){flash('The reason must contain 20 to 500 characters.');return}if(!window.confirm('Revoke this 3-point referral reward? This action will be permanently recorded in the admin audit log.'))return;setBusy(row.id);const {data,error}=await supabase.rpc('admin_revoke_referral',{p_referral_id:row.id,p_reason:reason.trim()});setBusy('');if(error)flash(error.message);else{flash(data?.message||'Referral reward revoked.');await load()}}
 return <section className="admin-list referral-admin-queue"><div className="community-section-head"><h3>Referral integrity review</h3><button onClick={()=>void load()}>Refresh</button></div><p className="muted">Review referral qualification records. Revocation requires AAL2 administrator access, a documented reason and an audit entry.</p>{loading?<p className="muted">Loading referral records…</p>:rows.length?rows.map(row=><div className="admin-row" key={row.id}><div><b>{row.referrer_name} invited {row.referred_name}</b><small>Code {row.referral_code} · {row.status} · {row.points_awarded} points · {new Date(row.created_at).toLocaleString()}</small>{row.revocation_reason&&<small>Reason: {row.revocation_reason}</small>}</div><div className="admin-actions">{row.status==='qualified'&&<button disabled={busy===row.id} onClick={()=>void revoke(row)}>Revoke reward</button>}</div></div>):<p className="muted">No referral records yet.</p>}</section>
}
