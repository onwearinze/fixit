import {useCallback,useEffect,useState} from 'react';
import {Award,ArrowLeftRight,BadgeCheck,CheckCircle2,ChevronDown,ChevronUp,Clock3,Copy,Gift,Info,Layers3,Share2,ShieldAlert,Users} from 'lucide-react';
import {supabase} from '../lib/supabase';
import {fixitPrompt,fixitConfirm,fixitAlert} from '../lib/dialogs';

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

declare global { interface Window { solana?: { isPhantom?: boolean; isSolflare?: boolean; publicKey?: { toString(): string }; connect?: () => Promise<{ publicKey?: { toString(): string } }>; signMessage?: (message:Uint8Array,display?:string) => Promise<{signature:Uint8Array}|Uint8Array>; disconnect?: () => Promise<void> }; solflare?: { isSolflare?: boolean; publicKey?: { toString(): string }; connect?: () => Promise<{ publicKey?: { toString(): string } }>; signMessage?: (message:Uint8Array,display?:string) => Promise<{signature:Uint8Array}|Uint8Array> } } }

export function CommunityBadgeCollection({userId,localityVerified,flash}:{userId:string;localityVerified:boolean;flash:(s:string)=>void}){
 const [nftEnabled,setNftEnabled]=useState(false),[claims,setClaims]=useState<Record<string,any>>({}),[walletAddress,setWalletAddress]=useState(''),[mintBusy,setMintBusy]=useState('');
 const [earned,setEarned]=useState<EarnedBadgeRow[]>([]);
 const [loading,setLoading]=useState(true),[loadError,setLoadError]=useState(false);
 useEffect(()=>{
  let active=true;
  async function load(){
   if(!supabase){if(active)setLoading(false);return}
   const [{data,error},{data:flags},{data:claimRows,error:claimError}]=await Promise.all([
    supabase.from('community_badges_earned').select('badge,tier,awarded_at,qualifying_points_at_award').eq('user_id',userId).order('tier',{ascending:true}),
    supabase.from('fixit_feature_flags').select('key,enabled,implementation_ready').eq('key','badge_nft_minting_enabled').maybeSingle(),
    supabase.from('fixit_badge_nft_claims').select('badge,status,asset_address,transaction_signature,network').eq('user_id',userId)
   ]);
   if(!active)return;
   if(error){setLoadError(true);flash('Your achievement badges could not be loaded. Please try again later.');}
   else setEarned((data||[]) as EarnedBadgeRow[]);
   setNftEnabled(flags?.enabled===true&&flags?.implementation_ready===true);
   if(!claimError)setClaims(Object.fromEntries((claimRows||[]).map((row:any)=>[row.badge,row])));
   setLoading(false);
  }
  void load();
  return()=>{active=false};
 },[userId,flash]);
 const earnedByName=new Map(earned.map(item=>[item.badge,item]));
 async function connectWallet(){
  if(!nftEnabled){flash('Badge NFT minting is currently locked by FixIt administrators.');return ''}
  const provider=window.solana||window.solflare;
  if(!provider?.connect){flash('Install or open a supported Solana wallet such as Phantom or Solflare, then try again.');return ''}
  try{const result=await provider.connect();const address=result.publicKey?.toString()||provider.publicKey?.toString()||'';if(!address)throw new Error('Wallet did not return a public address.');setWalletAddress(address);return address}catch(error){flash(error instanceof Error?error.message:'Wallet connection was cancelled.');return ''}
 }
 async function claimBadge(badge:string){
  if(!nftEnabled||mintBusy)return;
  const wallet=walletAddress||await connectWallet();if(!wallet)return;
  if(!supabase)return;
  setMintBusy(badge);
  try{
   const provider=window.solana||window.solflare;
   if(!provider?.signMessage)throw new Error('This wallet does not support message signing. Use Phantom or Solflare to verify wallet ownership.');
   const signedAt=Date.now(),nonce=crypto.randomUUID();
   const message=`FixIt 9ja badge NFT claim\\nuser:${userId}\\nbadge:${badge}\\nwallet:${wallet}\\ntimestamp:${signedAt}\\nnonce:${nonce}`;
   const signed=await provider.signMessage(new TextEncoder().encode(message),'utf8');
   const signatureBytes=signed instanceof Uint8Array?signed:signed.signature;
   const signatureBase64=btoa(Array.from(signatureBytes).map(value=>String.fromCharCode(value)).join(''));
   const {data,error}=await supabase.functions.invoke('mint-badge-nft',{body:{badge,wallet_address:wallet,message,signature_base64:signatureBase64,signed_at:signedAt,nonce}});
   if(error)throw error;
   if(!data?.success)throw new Error(data?.message||'NFT minting could not be completed.');
   setClaims(current=>({...current,[badge]:{badge,status:'minted',asset_address:data.asset_address,transaction_signature:data.transaction_signature,network:'devnet'}}));
   flash(`${badge} badge NFT minted on Solana Devnet.`);
  }catch(error){flash(error instanceof Error?error.message:'NFT minting failed. Please try again later.')}
  finally{setMintBusy('')}
 }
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
     {record&&<button type="button" className="badge-nft-claim" disabled={!nftEnabled||mintBusy!==''||claims[item.badge]?.status==='minted'} onClick={()=>void claimBadge(item.badge)}>{claims[item.badge]?.status==='minted'?'NFT minted':mintBusy===item.badge?'Minting…':nftEnabled?'Claim as NFT':'Claim as NFT · Locked'}</button>}
    </article>
   })
   }
  </div>
  {loading&&<p className="fixit-badge-loading">Loading your badge collection…</p>}
  <div className="badge-nft-panel">
   <img src={`${import.meta.env.BASE_URL}assets/profile-ui/nft-emblem.png`} alt=""/>
   <div><b>NFT badge claims</b><p>{nftEnabled?'Connect a Solana wallet to mint eligible badges on the Solana Devnet.':'Your earned FixIt badges are securely stored in your account. NFT claiming is not yet enabled and will become available only when an administrator activates it.'}</p>{walletAddress&&<small>Connected wallet: {walletAddress.slice(0,4)}…{walletAddress.slice(-4)}</small>}</div>
   <button type="button" className="btn btn-outline btn-small" disabled={!nftEnabled||!earned.length||mintBusy!==''} onClick={()=>void connectWallet()}>{walletAddress?'Wallet connected':nftEnabled?'Connect wallet':'Not enabled yet'}</button>
  </div>
  {Object.values(claims).filter((claim:any)=>claim.status==='minted').map((claim:any)=><p className="badge-nft-receipt" key={claim.badge}>{claim.badge} NFT · <a href={`https://explorer.solana.com/address/${claim.asset_address}?cluster=devnet`} target="_blank" rel="noreferrer">View on Solana Explorer</a></p>)}
 </section>
}

export function CommunityProfile({userId,localityVerified,flash}:{userId:string;localityVerified:boolean;flash:(s:string)=>void}){
 const [total,setTotal]=useState(0),[balance,setBalance]=useState(0),[qualifying,setQualifying]=useState(0),[lockedQualifying,setLockedQualifying]=useState(0),[transferred,setTransferred]=useState(0),[publicId,setPublicId]=useState(''),[ledger,setLedger]=useState<LedgerRow[]>([]),[transfers,setTransfers]=useState<LedgerRow[]>([]),[notices,setNotices]=useState<Notice[]>([]),[busy,setBusy]=useState(true);
 const [referrals,setReferrals]=useState<ReferralSummary|null>(null),[showPoints,setShowPoints]=useState(true),[showReferrals,setShowReferrals]=useState(true);
 const [showProfileRewards,setShowProfileRewards]=useState(true),[showPublicId,setShowPublicId]=useState(true),[transfersEnabled,setTransfersEnabled]=useState(false),[recipientId,setRecipientId]=useState(''),[transferAmount,setTransferAmount]=useState(''),[transferBusy,setTransferBusy]=useState(false),[transferRequestId,setTransferRequestId]=useState(()=>{try{return window.sessionStorage.getItem('fixit-points-transfer-request')||''}catch{return ''}});
 const load=useCallback(async()=>{if(!supabase)return;setBusy(true);const [{data:summary,error:pErr},{data:refSummary,error:rErr},{data:ns,error:nErr},{data:flags},{data:transferRows,error:tErr}]=await Promise.all([supabase.rpc('get_my_reward_summary'),supabase.rpc('get_my_referral_summary'),supabase.from('community_notifications').select('id,title,message,created_at,read_at').eq('user_id',userId).is('read_at',null).order('created_at',{ascending:false}).limit(12),supabase.from('fixit_feature_flags').select('key,enabled'),supabase.from('community_points_ledger').select('id,points,event_type,details,created_at').eq('user_id',userId).in('event_type',['points_transfer_in','points_transfer_out']).order('created_at',{ascending:false}).limit(30)]);if(pErr)flash(pErr.message);else{const p=Array.isArray(summary)?summary[0]:summary;if(p){const earned=Number(p.earned_points)||0;const received=Number(p.transferred_points)||0;setTotal(earned+received);setBalance(Number(p.points_balance)||0);setQualifying(Number(p.unlocked_qualifying_points??(localityVerified?p.qualifying_points:0))||0);setLockedQualifying(Number(p.locked_qualifying_points??(localityVerified?0:p.qualifying_points))||0);setTransferred(received);setPublicId(p.public_id||'');setLedger((p.recent||[]).map((row:Omit<LedgerRow,'id'> & {id?:string})=>({...row,id:row.id||`${row.created_at}:${row.event_type}:${row.points}`})))}}if(rErr)flash(rErr.message);else if(refSummary)setReferrals((Array.isArray(refSummary)?refSummary[0]:refSummary) as ReferralSummary);if(nErr)flash(nErr.message);else setNotices((ns||[]) as Notice[]);if(tErr)flash(tErr.message);else setTransfers((transferRows||[]) as LedgerRow[]);const f=flags||[];setShowProfileRewards(f.find((x:any)=>x.key==='rewards_profile_enabled')?.enabled!==false);setShowPublicId(f.find((x:any)=>x.key==='public_id_enabled')?.enabled!==false);setTransfersEnabled(localityVerified&&f.find((x:any)=>x.key==='points_transfers_enabled')?.enabled===true&&f.find((x:any)=>x.key==='public_id_enabled')?.enabled===true&&!f.find((x:any)=>x.key==='rewards_emergency_stop')?.enabled);setBusy(false)},[userId,localityVerified,flash]);
 useEffect(()=>{void load()},[load]);
 async function copyText(value:string,message:string){try{await navigator.clipboard.writeText(value);flash(message)}catch{flash('Could not copy. Please select and copy the text manually.')}}
 async function shareReferral(){if(!referrals?.referral_code)return;const url=`https://fixit9ja.org/?ref=${encodeURIComponent(referrals.referral_code)}`;const text=`Join FixIt 9ja and help make community needs visible. Use my referral link: ${url}`;try{if(navigator.share)await navigator.share({title:'Join FixIt 9ja',text,url});else await copyText(url,'Referral link copied.')}catch(error){if(error instanceof Error&&error.name==='AbortError')return;try{await navigator.clipboard.writeText(url);flash('Referral link copied. You can share it with your friends.')}catch{flash('Sharing is unavailable. Use the Copy link button instead.')}}}
 async function markRead(){if(!supabase||!notices.length)return;const {error}=await supabase.rpc('mark_my_notifications_read');if(error)flash(error.message);else setNotices([])}
 async function transferPoints(){if(!supabase||transferBusy)return;const amount=Number(transferAmount);if(!recipientId.trim()||!Number.isInteger(amount)||amount<1){flash('Enter a valid FixIt ID and whole-number points amount.');return}if(!await fixitConfirm(`Transfer ${amount.toLocaleString()} points to FixIt ID ${recipientId.trim().toUpperCase()}? This internal transfer cannot be reversed automatically.`))return;setTransferBusy(true);const requestId=transferRequestId||crypto.randomUUID();setTransferRequestId(requestId);try{window.sessionStorage.setItem('fixit-points-transfer-request',requestId)}catch{}const {data,error}=await supabase.rpc('transfer_fixit_points',{p_recipient_public_id:recipientId.trim().toUpperCase(),p_points:amount,p_request_id:requestId});setTransferBusy(false);if(error){flash(error.message);void supabase.rpc('record_failed_points_transfer_notification',{p_reason:'Your attempted points transfer could not be completed. No points were moved.'});}else{flash(data?.message||'Points transferred.');setRecipientId('');setTransferAmount('');setTransferRequestId('');try{window.sessionStorage.removeItem('fixit-points-transfer-request')}catch{}await load()}}
 const referralLink=referrals?`https://fixit9ja.org/?ref=${encodeURIComponent(referrals.referral_code)}`:'';
 return <section className="community-profile">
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
 async function revoke(row:any){if(!supabase||busy)return;const reason=await fixitPrompt('Provide an evidence-based reason for suspected referral fraud (20–500 characters).', '', {title:'Referral review',label:'Evidence-based reason',multiline:true,required:true});if(!reason)return;if(reason.trim().length<20||reason.trim().length>500){flash('The reason must contain 20 to 500 characters.');return}if(!await fixitConfirm('Revoke this 3-point referral reward? This action will be permanently recorded in the admin audit log.'))return;setBusy(row.id);const {data,error}=await supabase.rpc('admin_revoke_referral',{p_referral_id:row.id,p_reason:reason.trim()});setBusy('');if(error)flash(error.message);else{flash(data?.message||'Referral reward revoked.');await load()}}
 return <section className="admin-list referral-admin-queue"><div className="community-section-head"><h3>Referral integrity review</h3><button onClick={()=>void load()}>Refresh</button></div><p className="muted">Review referral qualification records. Revocation requires AAL2 administrator access, a documented reason and an audit entry.</p>{loading?<p className="muted">Loading referral records…</p>:rows.length?rows.map(row=><div className="admin-row" key={row.id}><div><b>{row.referrer_name} invited {row.referred_name}</b><small>Code {row.referral_code} · {row.status} · {row.points_awarded} points · {new Date(row.created_at).toLocaleString()}</small>{row.revocation_reason&&<small>Reason: {row.revocation_reason}</small>}</div><div className="admin-actions">{row.status==='qualified'&&<button disabled={busy===row.id} onClick={()=>void revoke(row)}>Revoke reward</button>}</div></div>):<p className="muted">No referral records yet.</p>}</section>
}


export function CommunityTokenCard({localityVerified}:{localityVerified:boolean}){
 const [visible,setVisible]=useState(true);
 useEffect(()=>{if(!supabase)return;supabase.from('fixit_feature_flags').select('enabled').eq('key','fix_token_display_enabled').maybeSingle().then(({data})=>setVisible(data?.enabled!==false))},[]);
 if(!visible)return null;
 return <section className="community-token-card profile-token-card"><div className="token-brand-mark"><img src={`${import.meta.env.BASE_URL}solana-fixit.png`} alt="Solana"/></div><div><small>FUTURE DIGITAL REWARD</small><b>FixIt Token</b><span>Balance · 0</span><p>{localityVerified?'Displayed for information only. Not currently issued, transferable or redeemable. No ticker or monetary value is assigned.':'Locality verification will be required for any future FixIt Token programme.'}</p></div><button className="btn btn-outline btn-small" disabled title="Wallet connection is not enabled for FixIt Token">Connect wallet · Coming later</button></section>;
}

export function ProfileBadgeAvatarSelector({userId,selected,onSelected,flash}:{userId:string;selected:string|null;onSelected:(badge:string|null)=>void;flash:(message:string)=>void}){
 const [earned,setEarned]=useState<EarnedBadgeRow[]>([]),[busy,setBusy]=useState(false);
 useEffect(()=>{let active=true;if(!supabase)return;supabase.from('community_badges_earned').select('badge,tier,awarded_at,qualifying_points_at_award').eq('user_id',userId).order('tier').then(({data,error})=>{if(!active)return;if(error)flash('Earned badges could not be loaded for avatar selection.');else setEarned((data||[]) as EarnedBadgeRow[])});return()=>{active=false}},[userId,flash]);
 async function choose(badge:string|null){if(!supabase||busy)return;setBusy(true);const {error}=await supabase.rpc('set_my_badge_avatar',{p_badge:badge});setBusy(false);if(error){flash(error.message);return}onSelected(badge);flash(badge?`${badge} badge selected as your profile avatar.`:'Your regular profile photo is now active.')}
 if(!earned.length)return null;
 return <section className="badge-avatar-selector"><div><b>Choose an earned badge as your profile image</b><p>Your uploaded photograph is retained; you can switch back at any time.</p></div><div className="badge-avatar-options"><button type="button" className={!selected?'selected':''} disabled={busy} onClick={()=>void choose(null)}>Use photo</button>{earned.map(row=>{const item=FIXIT_BADGES.find(b=>b.badge===row.badge);return item?<button type="button" key={row.badge} className={selected===row.badge?'selected':''} disabled={busy} onClick={()=>void choose(row.badge)} title={`Use ${row.badge} badge as avatar`}><img src={item.image} alt=""/><span>{row.badge}</span></button>:null})}</div></section>;
}
