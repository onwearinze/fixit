import {useEffect,useMemo,useRef,useState} from 'react';
import type {ReactNode,FormEvent} from 'react';
import {supabase,configured} from './lib/supabase';
import {demoNeeds} from './lib/demo';
import {CATEGORIES,STATES} from './lib/states';
import type {Need,Profile,VoteType} from './types';
import {Activity,ArrowDownWideNarrow,ArrowUpRight,BadgeCheck,BarChart3,Check,ChevronDown,ChevronRight,ClipboardList,Compass,FileText,Filter,Flag,HandHeart,Heart,Home,LogIn,LogOut,MapPin,Menu,Plus,Search,Shield,ThumbsDown,ThumbsUp,Upload,Users,Vote,X,Zap} from 'lucide-react';

type Tab='home'|'explore'|'report'|'impact'|'voting'|'profile'|'admin'|'about'|'privacy'|'cookies';
const statusLabel:Record<string,string>={submitted:'Submitted',under_review:'Under review',verified:'Verified',verified_qualified:'Verified · qualified',rejected:'Rejected',duplicate:'Duplicate',resolved:'Resolved',archived:'Archived'};
const initials=(s:string)=>s.split(' ').map(x=>x[0]).join('').slice(0,2).toUpperCase();
export default function App(){
 const [tab,setTab]=useState<Tab>('home'),[profile,setProfile]=useState<Profile|null>(null),[needs,setNeeds]=useState<Need[]>(demoNeeds),[loading,setLoading]=useState(false),[notice,setNotice]=useState(''),[query,setQuery]=useState(''),[category,setCategory]=useState('All categories'),[status,setStatus]=useState('All statuses'),[selected,setSelected]=useState<Need|null>(null),[authOpen,setAuthOpen]=useState(false),[menuOpen,setMenuOpen]=useState(false),[showReport,setShowReport]=useState(false),[votes,setVotes]=useState<Record<string,VoteType>>({});
 const [authMode,setAuthMode]=useState<'login'|'signup'>('signup');
 const [cookieChoice,setCookieChoice]=useState<string>(()=>localStorage.getItem('fixit-cookie-choice')||'');
 const autoLocalityCheck=useRef<Set<string>>(new Set());
  const [localityBusy,setLocalityBusy]=useState(false);
 const [photoUrl,setPhotoUrl]=useState(''),[photoSize,setPhotoSize]=useState<{width:number;height:number}|null>(null),[photoZoom,setPhotoZoom]=useState(1),[photoX,setPhotoX]=useState(0),[photoY,setPhotoY]=useState(0),[photoBusy,setPhotoBusy]=useState(false);
 useEffect(()=>{if(!supabase)return;supabase.auth.getSession().then(async({data})=>{if(data.session){const ok=await claimDeviceInstallation();if(ok)loadProfile(data.session.user.id)}});const {data:{subscription}}=supabase.auth.onAuthStateChange((_e,s)=>{if(s){void claimDeviceInstallation().then(ok=>{if(ok)loadProfile(s.user.id)})}else setProfile(null)});return()=>subscription.unsubscribe()},[]);
 async function claimDeviceInstallation():Promise<boolean>{if(!supabase)return false;try{let key=localStorage.getItem('fixit-installation-id');if(!key){key=crypto.randomUUID();localStorage.setItem('fixit-installation-id',key)}const {error}=await supabase.rpc('claim_device_installation',{p_device_key:key});if(error)throw error;return true}catch(error){await supabase.auth.signOut();setProfile(null);flash(error instanceof Error?error.message:'This app installation could not be verified.');return false}}
 async function loadProfile(id:string){if(!supabase)return;const {data}=await supabase.from('profiles').select('*').eq('id',id).maybeSingle();if(data){const {data:demographic}=await supabase.from('profile_demographics').select('gender').eq('user_id',id).maybeSingle();setProfile({...data,gender:demographic?.gender||null} as Profile)}}
 async function loadNeeds(){if(!supabase){setNeeds(demoNeeds);return}setLoading(true);const {data,error}=await supabase.from('needs_with_metrics').select('*').order('created_at',{ascending:false}).limit(100);if(error){setNotice(error.message);setNeeds(demoNeeds)}else {
    const rows = (data || []) as Need[];
    setNeeds(rows);
    const token = new URLSearchParams(window.location.search).get('report');
    if (token) {
      const shared = rows.find(n => n.share_token === token);
      if (shared) {
        setSelected(shared);
        setTab('explore');
      }
    }
  }
  setLoading(false)}
 useEffect(()=>{loadNeeds()},[]);
 useEffect(()=>{const handler=(e:Event)=>{const kind=(e as CustomEvent).detail;setTab(kind==='cookies'?'cookies':'privacy')};window.addEventListener('fixit-open-policy',handler);return()=>window.removeEventListener('fixit-open-policy',handler)},[]);
 useEffect(()=>{if(!supabase||!profile)return;supabase.from('need_votes').select('need_id,vote').eq('user_id',profile.id).then(({data})=>{if(data){const next:Record<string,VoteType>={};data.forEach((v:any)=>next[v.need_id]=v.vote);setVotes(next)}})},[profile]);
 // If a resident previously submitted a pending locality review while travelling, re-check GPS when they return and open the app. This never changes their declared locality.
 useEffect(()=>{
  if(!supabase||!profile||profile.locality_verified||autoLocalityCheck.current.has(profile.id))return;
  let cancelled=false;
  (async()=>{
   const {data:pending}=await supabase!.from('locality_verification_requests').select('id').eq('user_id',profile.id).eq('status','pending').limit(1);
   if(cancelled||!pending?.length||!('geolocation' in navigator))return;
   autoLocalityCheck.current.add(profile.id);
   try{
    const pos=await new Promise<GeolocationPosition>((resolve,reject)=>navigator.geolocation.getCurrentPosition(resolve,reject,{enableHighAccuracy:true,timeout:12000,maximumAge:0}));
    if(cancelled)return;
    const {data,error}=await supabase!.rpc('submit_locality_location_request',{p_evidence_note:'Automatic return-home GPS recheck for an existing pending locality verification request.',p_latitude:pos.coords.latitude,p_longitude:pos.coords.longitude,p_accuracy_m:pos.coords.accuracy,p_location_captured_at:new Date(pos.timestamp).toISOString()});
    if(error)throw error;
    if(data?.automatic_verification){await loadProfile(profile.id);flash('Welcome home. Your current GPS location matches your declared residence, and your locality is now verified automatically.');}
   }catch{/* GPS denial or travel-away mismatch leaves the existing manual review pending. */}
  })();
  return()=>{cancelled=true};
 },[profile?.id,profile?.locality_verified]);

 const filtered=useMemo(()=>needs.filter(n=>(category==='All categories'||n.category===category)&&(status==='All statuses'||n.status===status)&&(`${n.title} ${n.description} ${n.community} ${n.lga} ${n.state}`).toLowerCase().includes(query.toLowerCase())),[needs,category,status,query]);
 function flash(s:string){setNotice(s);window.setTimeout(()=>setNotice(''),4500)}
 async function signOut(){await supabase?.auth.signOut();setProfile(null);setTab('home');flash('You have signed out.')}
 async function requestLocality(){
  if(!supabase||!profile)return;
  setLocalityBusy(true);
  let location:{latitude:number;longitude:number;accuracy:number;capturedAt:string}|null=null;
  try{
   if(!('geolocation' in navigator))throw new Error('This browser does not support device location.');
   const position=await new Promise<GeolocationPosition>((resolve,reject)=>{
    navigator.geolocation.getCurrentPosition(resolve,reject,{enableHighAccuracy:true,timeout:20000,maximumAge:0});
   });
   location={
    latitude:position.coords.latitude,
    longitude:position.coords.longitude,
    accuracy:position.coords.accuracy,
    capturedAt:new Date(position.timestamp).toISOString()
   };
  }catch(error){
   const message=error instanceof GeolocationPositionError
    ? error.code===error.PERMISSION_DENIED?'Location permission was denied.':error.code===error.TIMEOUT?'The location check timed out.':'Device location is unavailable.'
    : error instanceof Error?error.message:'Device location is unavailable.';
   flash(message+' You can still request manual locality review.');
  }
  const evidence=window.prompt(
   location
    ? 'GPS location captured. Briefly explain how FixIt can verify that you live in this community. Do not enter sensitive identity numbers.'
    : 'GPS could not be captured. Briefly explain how FixIt can verify that you live in this community. Do not enter sensitive identity numbers.'
  );
  if(!evidence||evidence.trim().length<10){
   flash('Please provide a short explanation of at least 10 characters. No request was submitted.');
   setLocalityBusy(false);
   return;
  }
  try{
  const {data,error}=await supabase.rpc('submit_locality_location_request',{
 p_evidence_note:evidence.trim(),
 p_latitude:location?.latitude??null,
 p_longitude:location?.longitude??null,
 p_accuracy_m:location?.accuracy??null,
 p_location_captured_at:location?.capturedAt??null
});
if(error)throw error;
await loadProfile(profile.id);

if(data?.automatic_verification){
 flash(data.message || 'Your GPS location matched your declared locality. Locality automatically verified.');
}else if(location){
 flash(data?.message || 'GPS matched a ward, but it does not match your declared locality. Verification remains pending.');
}else{
 flash(data?.message || 'Locality request submitted for manual review. GPS was unavailable.');
};
  }catch(error){
   const dbError = error && typeof error === 'object'
    ? error as {message?:unknown;code?:unknown;details?:unknown;hint?:unknown}
    : null;
   const message = typeof dbError?.message === 'string'
    ? dbError.message
    : error instanceof Error ? error.message : 'Unknown submission error.';
   const code = typeof dbError?.code === 'string' ? dbError.code : '';
   const details = typeof dbError?.details === 'string' ? dbError.details : '';
   const hint = typeof dbError?.hint === 'string' ? dbError.hint : '';
   flash([message,code,details,hint].filter(Boolean).join(' · '));
  }finally{
   setLocalityBusy(false);
  }
 }

function chooseProfilePhoto(file: File) {
  if (!file.type.startsWith('image/')) {
    flash('Please select an image.');
    return;
  }
  if (file.size > 8 * 1024 * 1024) {
    flash('Image must not exceed 8MB.');
    return;
  }
  if (photoUrl) URL.revokeObjectURL(photoUrl);
  const nextUrl = URL.createObjectURL(file);
  const preview = new Image();
  preview.onload = () => {
    setPhotoSize({width:preview.naturalWidth,height:preview.naturalHeight});
    setPhotoUrl(nextUrl);
    setPhotoZoom(1);
    setPhotoX(0);
    setPhotoY(0);
  };
  preview.onerror = () => {
    URL.revokeObjectURL(nextUrl);
    flash('This image could not be opened. Please choose another image.');
  };
  preview.src = nextUrl;
}

function closePhotoEditor() {
  if (photoUrl) URL.revokeObjectURL(photoUrl);
  setPhotoUrl('');
  setPhotoSize(null);
  setPhotoZoom(1);
  setPhotoX(0);
  setPhotoY(0);
}

async function saveProfilePhoto() {
  if (!profile || !supabase || !photoUrl || photoBusy) return;
  setPhotoBusy(true);
  try {
    const image = new Image();
    image.src = photoUrl;
    await new Promise<void>((resolve, reject) => {
      image.onload = () => resolve();
      image.onerror = () => reject(new Error('Could not read this image.'));
    });
    const side = Math.min(image.naturalWidth, image.naturalHeight);
    const cropSide = side / photoZoom;
    const maxOffsetX = (image.naturalWidth - cropSide) / 2;
    const maxOffsetY = (image.naturalHeight - cropSide) / 2;
    const centerX = image.naturalWidth / 2 + photoX * maxOffsetX;
    const centerY = image.naturalHeight / 2 + photoY * maxOffsetY;
    const sx = Math.max(0, Math.min(image.naturalWidth - cropSide, centerX - cropSide / 2));
    const sy = Math.max(0, Math.min(image.naturalHeight - cropSide, centerY - cropSide / 2));
    const canvas = document.createElement('canvas');
    canvas.width = 512;
    canvas.height = 512;
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Could not prepare the cropped image.');
    ctx.drawImage(image, sx, sy, cropSide, cropSide, 0, 0, 512, 512);
    const blob = await new Promise<Blob>((resolve, reject) => canvas.toBlob(value => value ? resolve(value) : reject(new Error('Image processing failed.')), 'image/jpeg', 0.9));
    const path = profile.id + '/' + Date.now() + '.jpg';
    const { error: uploadError } = await supabase.storage.from('profile-photos').upload(path, blob, { upsert: false, contentType: 'image/jpeg' });
    if (uploadError) throw uploadError;
    const { data } = supabase.storage.from('profile-photos').getPublicUrl(path);
    const { error: updateError } = await supabase.rpc('set_my_avatar', { p_avatar_url: data.publicUrl });
    if (updateError) {
      await supabase.storage.from('profile-photos').remove([path]);
      throw updateError;
    }
    await loadProfile(profile.id);
    closePhotoEditor();
    flash('Profile photo updated successfully.');
  } catch (error) {
    flash(error instanceof Error ? error.message : 'Photo upload failed.');
  } finally {
    setPhotoBusy(false);
  }
}

async function removeProfilePhoto() {
  if (!profile || !supabase || !profile.avatar_url || photoBusy) return;
  if (!window.confirm('Remove your profile photo?')) return;
  setPhotoBusy(true);
  try {
    const marker = '/storage/v1/object/public/profile-photos/';
    const url = new URL(profile.avatar_url);
    const index = url.pathname.indexOf(marker);
    if (index < 0) throw new Error('The profile photo storage path could not be identified.');
    const path = decodeURIComponent(url.pathname.slice(index + marker.length));
    const { error: updateError } = await supabase.rpc('set_my_avatar', { p_avatar_url: null });
    if (updateError) throw updateError;
    await loadProfile(profile.id);
    const { error: removeError } = await supabase.storage.from('profile-photos').remove([path]);
    if (removeError) flash('Profile photo removed. An old storage copy could not be cleared.');
    else flash('Profile photo removed successfully.');
  } catch (error) {
    flash(error instanceof Error ? error.message : 'Could not remove profile photo.');
  } finally {
    setPhotoBusy(false);
  }
}


async function deleteAccount() {
  if (!supabase || !profile) return;

  const confirmed = window.confirm(
    'Permanently delete your FixIt account and associated data? This action cannot be undone.'
  );
  if (!confirmed) return;

  try {
    const { error } = await supabase.functions.invoke('delete-account');

    if (error) throw error;

    await supabase.auth.signOut();
    setProfile(null);
    setTab('home');
    flash('Your account deletion request was completed.');
  } catch (error) {
    flash(error instanceof Error ? error.message : 'Account deletion failed.');
  }
}

async function editProfile() {
  const currentProfile = profile;
  const client = supabase;

  if (!currentProfile || !client) return;

  const lastEdit = currentProfile.last_profile_edit_at;

  if (lastEdit) {
    const elapsed = Date.now() - new Date(lastEdit).getTime();
    const cooldown = 180 * 86400000;

    if (elapsed < cooldown) {
      const days = Math.ceil((cooldown - elapsed) / 86400000);
      flash('Your profile is locked. You can edit it again in ' + days + ' days.');
      return;
    }
  }

  const displayName = window.prompt('Display name:', currentProfile.display_name);
  if (displayName === null || !displayName.trim()) return;

  const state = window.prompt('State:', currentProfile.state);
  if (state === null) return;

  const lga = window.prompt('Local Government Area:', currentProfile.lga);
  if (lga === null) return;

  const community = window.prompt('Community:', currentProfile.community);
  if (community === null) return;

  const { error } = await client.rpc('update_my_profile', {
    p_display_name: displayName.trim(),
    p_state: state.trim(),
    p_lga: lga.trim(),
    p_community: community.trim()
  });

  if (error) {
    flash(error.message);
    return;
  }

  await loadProfile(currentProfile.id);
  flash('Profile updated. If you changed your locality, request locality verification again.');
}


async function editGender() {
  if (!profile || !supabase) return;
  const current = profile.gender === 'male' ? 'Male' : profile.gender === 'female' ? 'Female' : profile.gender === 'prefer_not_to_say' ? 'Prefer not to say' : '';
  const input = window.prompt('Gender: Male, Female, or Prefer not to say. Leave blank to remove this information.', current);
  if (input === null) return;
  const value = input.trim().toLowerCase();
  const gender = value === 'male' ? 'male' : value === 'female' ? 'female' : ['prefer not to say','prefer_not_to_say'].includes(value) ? 'prefer_not_to_say' : value === '' ? null : undefined;
  if (gender === undefined) { flash('Choose Male, Female, or Prefer not to say.'); return; }
  const {error} = await supabase.rpc('set_my_gender',{p_gender:gender});
  if (error) { flash(error.message); return; }
  await loadProfile(profile.id);
  flash('Gender preference updated. It does not affect locality verification or voting eligibility.');
}

async function castVote(n:Need,type:VoteType){if(!profile){setAuthOpen(true);return}if(!configured){flash('Voting is available after connecting the FixIt cloud backend.');return}let reason:string|undefined;let challengerPublic=false;if(type==='challenge'){reason=window.prompt('Why do you believe this report is inaccurate, duplicated or already resolved? Please provide a specific reason.')||undefined;if(!reason||reason.trim().length<30||reason.trim().length>150){flash('A challenge reason must be between 30 and 150 characters.');return}challengerPublic=window.confirm('Would you like your name shown publicly with this challenge? Choose Cancel to keep your identity private.');}const {data,error}=await supabase!.rpc('cast_need_vote',{p_need_id:n.id,p_vote_type:type,p_reason:reason||null,p_challenger_public:challengerPublic});if(error)flash(error.message);else{setVotes(v=>({...v,[n.id]:type}));flash(data?.message||'Your vote has been recorded.');loadNeeds()}}
 const openReport=()=>{if(!profile){setAuthOpen(true);flash('Create an account and verify your locality before reporting.');return}setShowReport(true);setTab('report')};
 const nav=[{id:'home' as Tab,label:'Home',icon:Home},{id:'explore' as Tab,label:'Explore',icon:Compass},{id:'report' as Tab,label:'Report a need',icon:Plus},{id:'impact' as Tab,label:'Impact',icon:HandHeart},{id:'voting' as Tab,label:'Voting',icon:Vote},{id:'profile' as Tab,label:'My profile',icon:Users}];
 return <div className="app-shell"><header className="topbar"><button className="brand" onClick={()=>setTab('home')}><span className="brand-mark">F<span>✓</span></span><span><b>FixIt</b><small>Let's FixIt.</small></span></button><div className="top-actions"><span className="national-tag"><span className="pulse"/> Nigeria-wide</span>{profile?<button className="avatar" onClick={()=>setTab('profile')}>{initials(profile.display_name||'FixIt User')}</button>:<button className="btn btn-outline btn-small" onClick={()=>setAuthOpen(true)}><LogIn size={15}/> Sign in</button>}<button className="mobile-menu" onClick={()=>setMenuOpen(!menuOpen)}><Menu/></button></div></header>
 <div className="layout"><aside className={`sidebar ${menuOpen?'open':''}`}><div className="side-label">WORKSPACE</div>{nav.map(item=><button key={item.id} className={`nav-item ${tab===item.id?'active':''}`} onClick={()=>{if(item.id==='report')openReport();else setTab(item.id);setMenuOpen(false)}}><item.icon size={18}/><span>{item.label}</span>{item.id==='report'&&<span className="nav-plus">+</span>}</button>)}{profile&&['admin','verifier','moderator'].includes(profile.role)&&<><div className="side-label side-label-spaced">MANAGEMENT</div><button className={`nav-item ${tab==='admin'?'active':''}`} onClick={()=>setTab('admin')}><Shield size={18}/><span>Admin workspace</span></button></>}<div className="sidebar-bottom"><div className="sidebar-callout"><div className="callout-icon"><Heart size={17}/></div><b>Every community matters.</b><p>Help make local needs visible and actionable.</p><button onClick={openReport}>Report a need <ArrowUpRight size={14}/></button></div><div className="side-foot">FIXIT FOUNDATION · NIGERIA</div></div></aside>
 <main className="main-content"><div className="mobile-greeting"><span>FIXIT COMMUNITY</span><b>Let's make things better.</b></div>{!configured&&<div className="demo-banner"><span><Activity size={16}/> Preview mode</span><p>Sample data is displayed. Connect Supabase to enable accounts, reports, voting and live data.</p></div>}
 {tab==='home'&&<><section className="hero"><div className="hero-copy"><span className="eyebrow">COMMUNITY-POWERED CHANGE</span><h1>See a need.<br/><em>Let's FixIt.</em></h1><p>Make the needs in your community visible. Bring neighbours together. Help turn shared concerns into real action.</p><div className="hero-actions"><button className="btn btn-light" onClick={openReport}><Plus size={17}/> Report a community need</button><button className="btn btn-ghost" onClick={()=>setTab('explore')}>Explore needs <ArrowUpRight size={16}/></button></div></div><div className="hero-art"><div className="hero-orbit orbit-one"/><div className="hero-orbit orbit-two"/><div className="hero-illustration"><MapPin size={48}/><span className="pin-dot">✓</span></div><div className="floating-note note-one"><Check size={14}/> Community verified</div><div className="floating-note note-two"><Heart size={14}/> Neighbours united</div></div><div className="hero-footer"><span><span className="mini-dot"/> COMMUNITY FIRST</span><span>36 STATES + FCT</span></div></section><section className="stats-grid"><Stat icon={<ClipboardList/>} label="Community needs" value={needs.length.toLocaleString()} detail="Visible reports"/><Stat icon={<BadgeCheck/>} label="Verified needs" value={needs.filter(n=>['verified','verified_qualified'].includes(n.status)).length.toLocaleString()} detail="Passed review"/><Stat icon={<HandHeart/>} label="Priority needs" value={needs.filter(n=>(n.priority_score||0)>=65).length.toLocaleString()} detail="Ready for attention"/><Stat icon={<MapPin/>} label="States & FCT" value="37" detail="National coverage"/></section><SectionTitle title="Needs gaining attention" subtitle="Explore community reports and add your local voice." action="See all needs" onAction={()=>setTab('explore')}/><NeedList needs={filtered.slice(0,3)} onSelect={setSelected} onVote={castVote} votes={votes} signedIn={!!profile}/><section className="bottom-cta"><div><span className="eyebrow">YOUR COMMUNITY. YOUR VOICE.</span><h2>Something needs fixing?</h2><p>Share what your community needs. Give others a chance to support it.</p></div><button className="btn btn-primary" onClick={openReport}>Make a report <ArrowUpRight size={16}/></button></section></>}
 {tab==='explore'&&<><PageHeading eyebrow="DISCOVER COMMUNITY NEEDS" title="Explore needs" subtitle="Find reports, see what your neighbours support and follow progress."/><div className="filter-bar"><div className="searchbox"><Search size={17}/><input placeholder="Search needs, communities or locations" value={query} onChange={e=>setQuery(e.target.value)}/></div><select value={category} onChange={e=>setCategory(e.target.value)}><option>All categories</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select><select value={status} onChange={e=>setStatus(e.target.value)}><option>All statuses</option>{Object.keys(statusLabel).map(s=><option key={s} value={s}>{statusLabel[s]}</option>)}</select></div><div className="results-row"><span>{filtered.length} reports found</span><button className="sort-btn"><ArrowDownWideNarrow size={15}/> Latest first</button></div><NeedList needs={filtered} onSelect={setSelected} onVote={castVote} votes={votes} signedIn={!!profile}/></>}
 {tab==='report'&&<><PageHeading eyebrow="COMMUNITY REPORTING" title="Report a need" subtitle="Tell Nigeria what your community needs. A clear report helps others understand and support it."/><ReportForm profile={profile} onDone={()=>{setShowReport(false);setTab('explore');loadNeeds();flash('Your community need has been submitted.')}} onCancel={()=>setTab('home')} flash={flash} /></>}
 {tab==='impact'&&<><PageHeading eyebrow="TRANSPARENCY & ACCOUNTABILITY" title="Impact tracker" subtitle="Follow needs through verification, referral, intervention and resolution."/><div className="impact-empty"><div className="impact-icon"><HandHeart size={30}/></div><h3>Impact begins with visibility.</h3><p>As FixIt projects and government referrals become active, this space will publish their milestones, funding and verified outcomes.</p><button className="btn btn-primary" onClick={()=>setTab('explore')}>Explore community needs</button></div><div className="info-strip"><Shield size={20}/><div><b>Accountability is part of the work.</b><p>FixIt will publish project budgets, funding received, progress evidence and completion records for its direct interventions.</p></div></div></>}
 {tab==='voting'&&<VotingPanel profile={profile} flash={flash}/>}
 {tab==='about'&&<AboutPage profile={profile} flash={flash}/>}
 {tab==='privacy'&&<PolicyPage kind="privacy"/>}
 {tab==='cookies'&&<PolicyPage kind="cookies"/>}
 {tab==='profile'&&<><PageHeading eyebrow="YOUR FIXIT ACCOUNT" title="My profile" subtitle="Your account, verified locality and community participation."/>{profile?<div className="profile-card"><div className="profile-avatar">{profile.avatar_url ? <img src={profile.avatar_url} alt="Profile photo" /> : initials(profile.display_name)}</div>
<div className="profile-photo-actions">
  <label className="btn btn-outline profile-photo-change">Change profile photo
    <input type="file" accept="image/jpeg,image/png,image/webp" onChange={e=>{const file=e.target.files?.[0];if(file)chooseProfilePhoto(file);e.currentTarget.value='';}} />
  </label>
  {profile.avatar_url && <button className="btn btn-outline profile-photo-remove" onClick={()=>void removeProfilePhoto()} disabled={photoBusy}>Remove photo</button>}
</div>
<small className="profile-photo-hint">Adjust the image inside the circular frame before saving.</small><h2>{profile.display_name}</h2><p>{profile.community}, {profile.lga}, {profile.state}</p>{profile.gender && <p className="profile-gender">{profile.gender === 'prefer_not_to_say' ? 'Prefer not to say' : profile.gender === 'male' ? 'Male' : 'Female'}</p>}<button className="btn btn-outline profile-gender-edit" onClick={editGender}>Update gender</button><small className="profile-gender-note">Optional demographic information. Not used for locality verification.</small><span className={`status-pill ${profile.locality_verified?'verified':'pending'}`}>{profile.locality_verified?'Locality verified':'Locality verification pending'}</span>{!profile.locality_verified&&<div className="locality-request"><p>Voting is enabled after FixIt verifies that you live in this locality.</p><button className="btn btn-primary" onClick={requestLocality} disabled={localityBusy}>{localityBusy?'Submitting…':'Request locality verification'}</button></div>}<div className="profile-details"><div><span>Account role</span><b>{profile.role}</b></div><div><span>Voting eligibility</span><b>{profile.locality_verified?'Eligible in verified locality':'Not yet eligible'}</b></div></div><button className="btn btn-outline" onClick={editProfile}>Edit profile</button><button className="btn btn-outline" onClick={deleteAccount}>Delete my account</button><button className="btn btn-outline" onClick={signOut}><LogOut size={16}/> Sign out</button></div>:<div className="impact-empty"><div className="impact-icon"><Users size={28}/></div><h3>Join your community on FixIt</h3><p>Create an account to report needs, vote on local reports and follow progress.</p><button className="btn btn-primary" onClick={()=>setAuthOpen(true)}>Create account / Sign in</button></div>}</>}
 {tab==='admin'&&<AdminPanel profile={profile} needs={needs} flash={flash} refresh={loadNeeds}/>}
 </main></div><footer className="footer"><span>© {new Date().getFullYear()} FixIt Foundation</span><b>Let's FixIt.</b><button onClick={()=>setTab('about')}>About FixIt</button><button onClick={()=>setTab('privacy')}>Privacy policy</button><button onClick={()=>setTab('cookies')}>Cookie policy</button><span>Built for communities across Nigeria.</span></footer>{!cookieChoice&&<div className="cookie-banner"><div><b>Privacy and cookies</b><p>FixIt uses essential browser storage to keep your session and remember this notice. We do not use advertising cookies.</p></div><div><button className="btn btn-outline btn-small" onClick={()=>setTab('cookies')}>Cookie details</button><button className="btn btn-primary btn-small" onClick={()=>{localStorage.setItem('fixit-cookie-choice','essential-only');setCookieChoice('essential-only')}}>Continue</button></div></div>}
 {notice&&<div className="toast"><span>{notice}</span><button onClick={()=>setNotice('')}><X size={15}/></button></div>}
 {photoUrl&&<div className="modal-backdrop photo-editor-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)closePhotoEditor();}}><section className="modal photo-editor" role="dialog" aria-modal="true" aria-label="Adjust profile photo"><button className="modal-close" onClick={closePhotoEditor}><X/></button><h2>Adjust profile photo</h2><p>Move and zoom the image until the circular preview shows exactly what you want.</p><div className="photo-crop-window"><img src={photoUrl} alt="Profile photo crop preview" style={{transform:`translate(${-photoX*((photoSize?.width||1)-(Math.min(photoSize?.width||1,photoSize?.height||1)/photoZoom))*110/(Math.min(photoSize?.width||1,photoSize?.height||1)/photoZoom)}px, ${-photoY*((photoSize?.height||1)-(Math.min(photoSize?.width||1,photoSize?.height||1)/photoZoom))*110/(Math.min(photoSize?.width||1,photoSize?.height||1)/photoZoom)}px) scale(${photoZoom})`}} /></div><label>Zoom <input type="range" min="1" max="3" step="0.01" value={photoZoom} onChange={e=>setPhotoZoom(Number(e.target.value))}/></label><label>Horizontal position <input type="range" min="-1" max="1" step="0.01" value={photoX} onChange={e=>setPhotoX(Number(e.target.value))}/></label><label>Vertical position <input type="range" min="-1" max="1" step="0.01" value={photoY} onChange={e=>setPhotoY(Number(e.target.value))}/></label><div className="form-actions"><button className="btn btn-outline" onClick={closePhotoEditor} disabled={photoBusy}>Cancel</button><button className="btn btn-primary" onClick={()=>void saveProfilePhoto()} disabled={photoBusy}>{photoBusy?'Saving…':'Save photo'}</button></div></section></div>}
 {authOpen&&<AuthModal onClose={()=>setAuthOpen(false)} onNotice={flash}/>}
 {selected&&<NeedModal need={selected} profile={profile} vote={castVote} votes={votes} close={()=>setSelected(null)}/>}
 </div>
}
function Stat({icon,label,value,detail}:{icon:ReactNode;label:string;value:string;detail:string}){return <div className="stat-card"><div className="stat-icon">{icon}</div><div><span>{label}</span><b>{value}</b><small>{detail}</small></div></div>}
function PageHeading({eyebrow,title,subtitle}:{eyebrow:string;title:string;subtitle:string}){return <div className="page-heading"><span className="eyebrow">{eyebrow}</span><h1>{title}</h1><p>{subtitle}</p></div>}
function SectionTitle({title,subtitle,action,onAction}:{title:string;subtitle:string;action:string;onAction:()=>void}){return <div className="section-title"><div><h2>{title}</h2><p>{subtitle}</p></div><button onClick={onAction}>{action} <ChevronRight size={15}/></button></div>}
function NeedList({needs,onSelect,onVote,votes,signedIn}:{needs:Need[];onSelect:(n:Need)=>void;onVote:(n:Need,t:VoteType)=>void;votes:Record<string,VoteType>;signedIn:boolean}){if(!needs.length)return <div className="empty-state"><div className="empty-icon"><Search size={25}/></div><h3>No matching reports</h3><p>Try changing your search or filters.</p></div>;return <div className="need-list">{needs.map(n=><article className="need-card" key={n.id}><div className="need-card-top"><span className="category-tag">{n.category}</span><span className={`status-pill ${n.status==='verified'||n.status==='verified_qualified'?'verified':n.status==='rejected'?'rejected':'pending'}`}>{statusLabel[n.status]||n.status}</span></div><button className="need-title" onClick={()=>onSelect(n)}>{n.title}</button><p className="need-description">{n.description}</p><div className="need-meta"><span><MapPin size={14}/>{n.community}, {n.lga}, {n.state}</span><span><Users size={14}/>{n.people_affected.toLocaleString()} affected (est.)</span><span>{new Date(n.created_at).toLocaleDateString()}</span></div><div className="need-card-bottom"><div className="vote-counts"><span className="support-count"><ThumbsUp size={15}/>{n.support_count||0} support</span><span className="challenge-count"><ThumbsDown size={15}/>{n.challenge_count||0} challenge</span></div><div className="vote-actions"><button title="Support this need" className={votes[n.id]==='support'?'voted':''} onClick={()=>onVote(n,'support')}><ThumbsUp size={15}/> Support</button><button title="Challenge this report" className={votes[n.id]==='challenge'?'voted challenge-voted':''} onClick={()=>onVote(n,'challenge')}><ThumbsDown size={15}/> Challenge</button><button className="view-btn" onClick={()=>onSelect(n)}>Details <ChevronRight size={15}/></button>
  <button className="view-btn" onClick={async()=>{
    if (!n.share_token) return;
    const url = new URL(window.location.href);
    url.searchParams.set('report', n.share_token);
    try {
      if (navigator.share) await navigator.share({title:n.title,url:url.toString()});
      else {
        await navigator.clipboard.writeText(url.toString());
        alert('Report link copied.');
      }
    } catch(e) {
      if (!(e instanceof Error) || e.name !== 'AbortError') alert('Unable to share.');
    }
  }}>Share</button></div></div></article>)}</div>}

type VotingPoll = {id:string;title:string;description:string;poll_type:'presidential_election'|'community_issue';geographic_scope:'national'|'state'|'lga'|'community';state:string|null;lga:string|null;community:string|null;starts_at:string;ends_at:string;status:'draft'|'published'|'cancelled'};
type VotingCandidate = {id:string;poll_id:string;candidate_name:string;party_name:string|null;ballot_number:number};

function VotingPanel({profile,flash}:{profile:Profile|null;flash:(s:string)=>void}) {
  const [polls,setPolls]=useState<VotingPoll[]>([]);
  const [candidates,setCandidates]=useState<VotingCandidate[]>([]);
  const [voted,setVoted]=useState<Record<string,boolean>>({});
  const [results,setResults]=useState<Record<string,any>>({});
  const [busy,setBusy]=useState('');
  const [title,setTitle]=useState('');
  const [description,setDescription]=useState('');
  const [pollType,setPollType]=useState<'presidential_election'|'community_issue'>('community_issue');
  const [scope,setScope]=useState<'national'|'state'|'lga'|'community'>('national');
  const [state,setState]=useState(profile?.state||'');
  const [lga,setLga]=useState(profile?.lga||'');
  const [community,setCommunity]=useState(profile?.community||'');
  const [startsAt,setStartsAt]=useState('');
  const [endsAt,setEndsAt]=useState('');
  const [options,setOptions]=useState('');
  const isAdmin=profile?.role==='admin';
  const norm=(v:string|null|undefined)=>(v||'').trim().toLowerCase();

  async function load(){
    if(!supabase){setPolls([]);return;}
    const {data,error}=await supabase.from('voting_polls').select('*').order('created_at',{ascending:false});
    if(error){flash(error.message);return;}
    const rows=(data||[]) as VotingPoll[];
    setPolls(rows);
    if(rows.length){
      const {data:choices,error:choiceError}=await supabase.from('voting_candidates').select('*').in('poll_id',rows.map(p=>p.id)).order('ballot_number');
      if(choiceError)flash(choiceError.message);else setCandidates((choices||[]) as VotingCandidate[]);
    }else setCandidates([]);
  }
  useEffect(()=>{void load();},[profile?.id]);
  useEffect(()=>{
    if(!profile||!supabase)return;
    polls.filter(p=>p.status==='published').forEach(async p=>{
      const {data}=await supabase!.rpc('has_voted_in_poll',{p_poll_id:p.id});
      if(typeof data==='boolean')setVoted(v=>({...v,[p.id]:data}));
    });
  },[polls,profile?.id]);

  function matches(p:VotingPoll){
    if(!profile?.locality_verified)return false;
    if(p.geographic_scope==='national')return true;
    if(norm(profile.state)!==norm(p.state))return false;
    if(p.geographic_scope==='state')return true;
    if(norm(profile.lga)!==norm(p.lga))return false;
    if(p.geographic_scope==='lga')return true;
    return norm(profile.community)===norm(p.community);
  }
  async function createPoll(e:FormEvent){
    e.preventDefault();
    if(!supabase||!profile||!isAdmin)return;
    const entries=options.split('\n').map(x=>x.trim()).filter(Boolean).map((line,i)=>{
      const [name,...party]=line.split('|');
      return {candidate_name:name.trim(),party_name:party.join('|').trim()||null,ballot_number:i+1};
    });
    if(entries.length<2){flash('Add at least two candidates or voting options, one per line.');return;}
    if(entries.some(x=>x.candidate_name.length<2)){flash('Each candidate or option needs a name of at least two characters.');return;}
    if(!startsAt||!endsAt||new Date(endsAt)<=new Date(startsAt)){flash('Choose a valid voting start and end time.');return;}
    if(scope!=='national'&&!state.trim()){flash('Select a state for this poll.');return;}
    if((scope==='lga'||scope==='community')&&!lga.trim()){flash('Enter the LGA for this poll.');return;}
    if(scope==='community'&&!community.trim()){flash('Enter the community for this poll.');return;}
    setBusy('create');
    const {data:poll,error}=await supabase.from('voting_polls').insert({
      title:title.trim(),description:description.trim(),poll_type:pollType,
      geographic_scope:pollType==='presidential_election'?'national':scope,
      state:pollType==='presidential_election'||scope==='national'?null:state.trim(),
      lga:pollType==='presidential_election'||scope==='national'||scope==='state'?null:lga.trim(),
      community:pollType==='presidential_election'||scope!=='community'?null:community.trim(),
      starts_at:new Date(startsAt).toISOString(),ends_at:new Date(endsAt).toISOString(),status:'draft',created_by:profile.id
    }).select('*').single();
    if(error||!poll){flash(error?.message||'Could not create poll.');setBusy('');return;}
    const {error:choiceError}=await supabase.from('voting_candidates').insert(entries.map(x=>({...x,poll_id:poll.id})));
    if(choiceError){await supabase.from('voting_polls').delete().eq('id',poll.id);flash('Poll options could not be saved: '+choiceError.message);setBusy('');return;}
    setTitle('');setDescription('');setOptions('');setStartsAt('');setEndsAt('');
    flash('Poll created as a draft. Review it, then publish when ready.');
    await load();setBusy('');
  }
  async function setPollStatus(p:VotingPoll,status:'published'|'cancelled'){
    if(!supabase||!isAdmin)return;
    setBusy(p.id);
    const {error}=await supabase.from('voting_polls').update({status,updated_at:new Date().toISOString()}).eq('id',p.id);
    if(error)flash(error.message);else{flash(status==='published'?'Poll published.':'Poll cancelled.');await load();}
    setBusy('');
  }
  async function cast(p:VotingPoll,c:VotingCandidate){
    if(!profile){flash('Sign in and verify your locality before voting.');return;}
    if(!matches(p)){flash('Your verified locality does not match this poll’s geographic scope.');return;}
    if(voted[p.id]){flash('You have already voted in this poll.');return;}
    if(!window.confirm('Confirm your selection: '+c.candidate_name+'? You can vote only once in this poll.'))return;
    if(!supabase)return;
    setBusy(p.id);
    const {data,error}=await supabase.rpc('cast_poll_vote',{p_poll_id:p.id,p_candidate_id:c.id});
    if(error)flash(error.message);else{setVoted(v=>({...v,[p.id]:true}));flash(data?.message||'Vote recorded.');}
    setBusy('');
  }
  async function showResults(p:VotingPoll){
    if(!supabase)return;
    setBusy('results-'+p.id);
    const {data,error}=await supabase.rpc('get_poll_results',{p_poll_id:p.id});
    if(error)flash(error.message);else setResults(v=>({...v,[p.id]:data}));
    setBusy('');
  }
  const now=Date.now();
  return <>
    <PageHeading eyebrow="PUBLIC VOICE & DEMOCRATIC RESEARCH" title="Voting" subtitle="Participate in national mock elections and geographically scoped public-issue polls. Your ballot is private; published research uses aggregated results."/>
    {!profile&&<div className="form-note"><Shield size={18}/><span>Only signed-in users with verified localities can cast votes. You can browse published polls without signing in.</span></div>}
    {profile&&!profile.locality_verified&&<div className="form-note"><Shield size={18}/><span>Your locality must be verified before you can participate in any poll.</span></div>}
    {isAdmin&&<form className="report-form voting-admin-form" onSubmit={createPoll}>
      <h3>Create a voting poll</h3>
      <label>Poll title<input required minLength={5} maxLength={140} value={title} onChange={e=>setTitle(e.target.value)} placeholder="e.g. Presidential Mock Election 2027"/></label>
      <label>Description<textarea rows={3} maxLength={3000} value={description} onChange={e=>setDescription(e.target.value)} placeholder="Explain the purpose and neutral voting instructions."/></label>
      <div className="form-grid"><label>Poll type<select value={pollType} onChange={e=>{const v=e.target.value as 'presidential_election'|'community_issue';setPollType(v);if(v==='presidential_election')setScope('national')}}><option value="community_issue">Public issue poll</option><option value="presidential_election">Presidential mock election</option></select></label><label>Geographic scope<select disabled={pollType==='presidential_election'} value={scope} onChange={e=>setScope(e.target.value as typeof scope)}><option value="national">National</option><option value="state">State</option><option value="lga">LGA</option><option value="community">Community</option></select></label></div>
      {pollType==='presidential_election'&&<div className="form-note"><Shield size={16}/><span>Presidential mock elections are national polls. All verified users may participate once the poll opens.</span></div>}
      {pollType==='community_issue'&&scope!=='national'&&<div className="form-grid"><label>State<select required value={state} onChange={e=>setState(e.target.value)}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label>{(scope==='lga'||scope==='community')&&<label>Local Government Area<input required value={lga} onChange={e=>setLga(e.target.value)} placeholder="LGA"/></label>}{scope==='community'&&<label>Community<input required value={community} onChange={e=>setCommunity(e.target.value)} placeholder="Community"/></label>}</div>}
      <div className="form-grid"><label>Voting opens<input type="datetime-local" required value={startsAt} onChange={e=>setStartsAt(e.target.value)}/></label><label>Voting closes<input type="datetime-local" required value={endsAt} onChange={e=>setEndsAt(e.target.value)}/></label></div>
      <label>{pollType==='presidential_election'?'Candidates':'Voting options'}<textarea required rows={5} value={options} onChange={e=>setOptions(e.target.value)} placeholder={'One per line. For candidates, use: Candidate name | Party\nFor issue polls, use options such as: Yes\nNo\nUndecided'}/></label>
      <small className="muted">Each line becomes one ballot choice. Presidential candidates may include a party after the | character. Polls are saved as drafts and must be published by an administrator.</small>
      <button className="btn btn-primary" disabled={busy==='create'}>{busy==='create'?'Creating…':'Create draft poll'}</button>
    </form>}
    <div className="voting-list"><h3>Available polls</h3>
      {polls.filter(p=>p.status==='published'||isAdmin).map(p=>{
        const choices=candidates.filter(c=>c.poll_id===p.id);
        const active=p.status==='published'&&now>=new Date(p.starts_at).getTime()&&now<new Date(p.ends_at).getTime();
        const ended=now>=new Date(p.ends_at).getTime();
        const scopeText=p.geographic_scope==='national'?'National':p.geographic_scope==='state'?p.state||'State':p.geographic_scope==='lga'?`${p.lga}, ${p.state}`:`${p.community}, ${p.lga}, ${p.state}`;
        return <article className="voting-card" key={p.id}>
          <div className="voting-card-top"><span className="category-tag">{p.poll_type==='presidential_election'?'Presidential mock election':'Public issue poll'}</span><span className={`status-pill ${active?'verified':'pending'}`}>{p.status==='draft'?'Draft':p.status==='cancelled'?'Cancelled':active?'Voting open':ended?'Voting closed':'Scheduled'}</span></div>
          <h3>{p.title}</h3><p>{p.description}</p><div className="voting-meta"><span>{scopeText}</span><span>Opens {new Date(p.starts_at).toLocaleString()}</span><span>Closes {new Date(p.ends_at).toLocaleString()}</span></div>
          {p.status==='published'&&<div className="voting-choices">{choices.map(c=><div className="voting-choice" key={c.id}><div><b>{c.candidate_name}</b>{c.party_name&&<small>{c.party_name}</small>}</div><button className="btn btn-outline" disabled={!active||!profile?.locality_verified||!matches(p)||voted[p.id]||busy===p.id} onClick={()=>void cast(p,c)}>{voted[p.id]?'Vote recorded':'Vote'}</button></div>)}</div>}
          {profile?.locality_verified&&p.status==='published'&&!matches(p)&&<small className="muted">This poll is outside your verified geographic area.</small>}
          {p.status==='published'&&(ended||isAdmin)&&<div className="voting-results"><button className="btn btn-outline" disabled={busy==='results-'+p.id} onClick={()=>void showResults(p)}>{busy==='results-'+p.id?'Loading results…':'View aggregated results'}</button>{results[p.id]&&<div><b>{Number(results[p.id].total_votes||0).toLocaleString()} total votes</b><small className="muted">Gender and geographic groups with fewer than five ballots are suppressed for privacy.</small>{(results[p.id].candidates||[]).map((r:any)=><div className="voting-result-row" key={r.candidate_id}><b>{r.candidate_name}</b><span>{Number(r.votes||0).toLocaleString()} votes</span><small>Gender: {Object.entries(r.gender||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'No demographic data'}</small><small>State distribution: {Object.entries(r.states||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'No votes'}</small><small>LGA distribution: {Object.entries(r.lgas||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'No reportable groups'}</small></div>)}</div>}</div>}
          {isAdmin&&<div className="form-actions">{p.status==='draft'&&<button className="btn btn-primary" disabled={busy===p.id||choices.length<2} onClick={()=>void setPollStatus(p,'published')}>Publish poll</button>}{p.status!=='cancelled'&&<button className="btn btn-outline" disabled={busy===p.id} onClick={()=>void setPollStatus(p,'cancelled')}>Cancel poll</button>}</div>}
        </article>;
      })}
      {!polls.some(p=>p.status==='published'||isAdmin)&&<div className="impact-empty"><Vote size={28}/><h3>No polls are available yet.</h3><p>When FixIt administrators publish a mock election or public-issue poll, it will appear here.</p></div>}
    </div>
  </>;
}

function AboutPage({profile,flash}:{profile:Profile|null;flash:(s:string)=>void}) {
  const [title,setTitle]=useState('About FixIt 9ja');
  const [body,setBody]=useState('FixIt connects communities with the needs that matter most.');
  const [busy,setBusy]=useState(false);

  useEffect(()=>{
    if(!supabase)return;
    supabase.from('site_content')
      .select('title,body')
      .eq('content_key','about')
      .maybeSingle()
      .then(({data,error})=>{
        if(error)flash(error.message);
        else if(data){setTitle(data.title);setBody(data.body);}
      });
  },[]);

  async function save(){
    if(!supabase || profile?.role!=='admin'){
      flash('Administrator access required.');
      return;
    }
    setBusy(true);
    const {error}=await supabase.from('site_content').upsert({
      content_key:'about',title,body,published:true,
      updated_by:profile.id,updated_at:new Date().toISOString()
    },{onConflict:'content_key'});
    setBusy(false);
    flash(error?error.message:'About page updated successfully.');
  }

  return <section className="impact-empty">
    <PageHeading eyebrow="WHO WE ARE" title={title}
      subtitle="Community-powered action across Nigeria."/>
    <div style={{whiteSpace:'pre-wrap',textAlign:'left'}}>{body}</div>
    {profile?.role==='admin'&&<div className="report-form">
      <h3>Edit About page</h3>
      <label>Title<input value={title} onChange={e=>setTitle(e.target.value)}/></label>
      <label>Content<textarea rows={10} value={body} onChange={e=>setBody(e.target.value)}/></label>
      <button className="btn btn-primary" disabled={busy} onClick={save}>
        {busy?'Saving…':'Save About page'}
      </button>
    </div>}
  </section>;
}

function PolicyPage({kind}:{kind:'privacy'|'cookies'}) {
 const privacy=kind==='privacy';
 return <section className="policy-page"><PageHeading eyebrow="FIXIT 9JA · TRANSPARENCY" title={privacy?'Privacy Policy':'Cookie Policy'} subtitle={privacy?'How FixIt collects, uses, protects and shares information.':'How FixIt uses browser storage and similar technologies.'}/><p><b>Effective date:</b> 3 December 2026</p>{privacy?<><h2>1. Who we are</h2><p>FixIt 9ja is a community participation platform intended to help people identify local needs, support credible reports, participate in civic research and monitor responses to community priorities.</p><h2>2. Information we collect</h2><ul><li>Account details such as name, email address and password authentication data.</li><li>Residence locality details: state, Local Government Area and community/neighbourhood.</li><li>Optional gender information, including “prefer not to say”.</li><li>Locality verification evidence, GPS coordinates, GPS accuracy and capture time when you request location verification and grant browser location permission.</li><li>Reports, report evidence, support votes, challenges and reasons submitted by you.</li><li>Voting records and poll eligibility information. Individual ballots are private; published research results are aggregated.</li><li>Profile photographs you choose to upload, stored as cropped circular-profile images.</li><li>Basic technical and security information generated when the service operates, such as request logs and anti-abuse signals where enabled.</li></ul><h2>3. Why we use information</h2><p>We use information to create and secure accounts; verify declared residence; determine geographic eligibility; prevent duplicate or fraudulent participation; publish community reports; count support and challenges; administer polls; produce aggregated civic research; operate the service; and investigate abuse or technical faults.</p><h2>4. Location and residence verification</h2><p>GPS is requested only when you initiate locality verification or when FixIt rechecks an existing pending request after you open the app. A location match is compared with the locality you declared and available official boundary data. A mismatch does not automatically change your declared residence. A resident who is temporarily away may remain pending for manual review and can be automatically verified after returning if the location check matches. Browser location permission can be denied; manual review may still be available.</p><h2>5. Voting and demographic privacy</h2><p>One verified account may cast one ballot in each poll. Ballot records are kept separate from public profile display. FixIt may analyse ballots by candidate/option, gender and geographic area to understand participation patterns. Public result breakdowns suppress small groups to reduce the risk of identifying individuals. Results are not proof of an official election outcome and mock-election polls are not official elections.</p><h2>6. Public information</h2><p>Community reports and their locations, status and aggregate support information are intended to be visible to the public. Do not include private addresses, identity numbers, sensitive personal information or information about another person without a lawful basis and appropriate consent. Your password and individual voting choice are not displayed publicly.</p><h2>7. Service providers and sharing</h2><p>FixIt uses Supabase for authentication, database and file storage, and GitHub Pages or its configured hosting provider to deliver the web application. Information may be processed by these providers to operate the service. FixIt does not sell personal information. Information may be disclosed where required by law, to protect users or the service, or when you choose to share a public report.</p><h2>8. Retention and account deletion</h2><p>We retain information while needed to operate the platform, meet accountability requirements, resolve disputes and protect integrity. When an account is deleted, account credentials and directly linked personal profile data are removed; reports may remain visible with the author identity detached so community records and report history are not erased. Some audit or legally required records may be retained in a minimised form.</p><h2>9. Your choices and rights</h2><p>You may choose not to provide optional gender information, decline GPS permission, avoid uploading a profile photograph, and request account deletion. You may contact FixIt through its official channels to ask about access, correction or privacy concerns. Some locality information is necessary to determine geographic participation eligibility.</p><h2>10. Security and children</h2><p>FixIt applies access controls and technical safeguards, but no online service can guarantee absolute security. The platform is designed for community participation by adults; minors should not create accounts or submit personal information without appropriate guardian involvement.</p><h2>11. Changes and contact</h2><p>This policy may be updated as FixIt develops. The current version will be published here. For privacy questions, use the contact channel published on the official FixIt 9ja website.</p></>:<><h2>1. What are cookies and local storage?</h2><p>Cookies and browser storage are small pieces of information saved by your browser. FixIt may use essential storage to maintain authentication, security and basic application preferences.</p><h2>2. What FixIt uses</h2><ul><li><b>Essential authentication storage:</b> Supabase authentication uses browser storage to maintain your signed-in session and refresh it securely.</li><li><b>Notice preference:</b> FixIt stores your choice that you have seen this notice so it does not appear on every visit.</li><li><b>Application operation:</b> The browser may cache static application files to improve loading and support the installed web app.</li></ul><h2>3. Analytics and advertising</h2><p>The current FixIt application does not intentionally set advertising cookies or use cross-site advertising trackers. If analytics or optional tracking is introduced later, this policy and the consent controls will be updated before those technologies are enabled.</p><h2>4. Managing storage</h2><p>You can clear cookies and site data in your browser settings or sign out of FixIt. Clearing essential authentication storage may sign you out and require you to log in again. Blocking essential storage may prevent account features from working.</p><h2>5. Contact and updates</h2><p>For questions about browser storage, use the contact channel published on the official FixIt 9ja website. This policy may change when the technologies used by FixIt change.</p></>}</section>;
}

function AuthModal({onClose,onNotice}:{onClose:()=>void;onNotice:(s:string)=>void}){const [mode,setMode]=useState<'signup'|'login'>('signup'),[email,setEmail]=useState(''),[password,setPassword]=useState(''),[name,setName]=useState(''),[state,setState]=useState(''),[lga,setLga]=useState(''),[community,setCommunity]=useState(''),[gender,setGender]=useState(''),[busy,setBusy]=useState(false);async function submit(e:FormEvent){e.preventDefault();if(!supabase){onNotice('Connect Supabase to enable account registration.');return}setBusy(true);if(mode==='signup'){const {error}=await supabase.auth.signUp({email,password,options:{data:{display_name:name,state,lga,community,gender:gender||null}}});if(error)onNotice(error.message);else onNotice('Account created. Check your email to confirm your address.')}else{const {error}=await supabase.auth.signInWithPassword({email,password});if(error)onNotice(error.message);else onNotice('Welcome back to FixIt.')}setBusy(false);if(mode==='login')onClose()};return <div className="modal-backdrop" onMouseDown={onClose}><div className="modal auth-modal" onMouseDown={e=>e.stopPropagation()}><button className="modal-close" onClick={onClose}><X/></button><div className="modal-brand"><span className="brand-mark">F<span>✓</span></span><b>Join FixIt</b></div><h2>{mode==='signup'?'Give your community a voice.':'Welcome back.'}</h2><p>{mode==='signup'?'Create an account to report and support needs in your locality.':'Sign in to continue to your community.'}</p>{mode==='signup'&&<div className="locality-signup-warning"><b>Important: enter your actual place of residence.</b><p>These details determine which community activities, reports and location-based votes you can participate in. Do not enter a place simply because you are visiting it. If you live there but are temporarily away, you may submit a locality verification request for manual review. When you return home and open FixIt, GPS can automatically verify you if it matches your declared locality and the official location boundary checks.</p><p>Entering a locality where you do not reside will not qualify you for automatic verification.</p></div>}<form onSubmit={submit}>{mode==='signup'&&<><label>Full name<input required value={name} onChange={e=>setName(e.target.value)} placeholder="Your name"/></label><div className="form-grid"><label>State<select required value={state} onChange={e=>setState(e.target.value)}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label><label>Local Government Area<input required value={lga} onChange={e=>setLga(e.target.value)} placeholder="Your LGA"/></label></div><label>Community / neighbourhood<input required value={community} onChange={e=>setCommunity(e.target.value)} placeholder="Your community"/></label><label>Gender (optional)<select value={gender} onChange={e=>setGender(e.target.value)}><option value="">Select gender (optional)</option><option value="male">Male</option><option value="female">Female</option><option value="prefer_not_to_say">Prefer not to say</option></select><small className="muted">Optional. It does not affect locality verification or voting eligibility.</small></label></>}<label>Email address<input type="email" required value={email} onChange={e=>setEmail(e.target.value)} placeholder="you@example.com"/></label><label>Password<input type="password" required minLength={8} value={password} onChange={e=>setPassword(e.target.value)} placeholder="At least 8 characters"/></label><button className="btn btn-primary btn-full" disabled={busy}>{busy?'Please wait…':mode==='signup'?'Create account':'Sign in'}</button></form><div className="auth-switch">{mode==='signup'?'Already have an account?':'New to FixIt?'} <button onClick={()=>setMode(mode==='signup'?'login':'signup')}>{mode==='signup'?'Sign in':'Create an account'}</button></div><small className="fine-print">By continuing, you agree to use FixIt responsibly and provide accurate community information. Read our <button type="button" className="inline-policy" onClick={()=>{onClose();window.dispatchEvent(new CustomEvent('fixit-open-policy',{detail:'privacy'}))}}>Privacy Policy</button> and <button type="button" className="inline-policy" onClick={()=>{onClose();window.dispatchEvent(new CustomEvent('fixit-open-policy',{detail:'cookies'}))}}>Cookie Policy</button>.</small></div></div>}
function ReportForm({profile,onDone,onCancel,flash}:{profile:Profile|null;onDone:()=>void;onCancel:()=>void;flash:(s:string)=>void}){const [title,setTitle]=useState(''),[description,setDescription]=useState(''),[category,setCategory]=useState(''),[state,setState]=useState(profile?.state||''),[lga,setLga]=useState(profile?.lga||''),[community,setCommunity]=useState(profile?.community||''),[people,setPeople]=useState(''),[urgency,setUrgency]=useState('medium'),[solution,setSolution]=useState(''),[files,setFiles]=useState<FileList|null>(null),[busy,setBusy]=useState(false);async function submit(e:FormEvent){e.preventDefault();if(!supabase||!profile){flash('Cloud account required to submit reports.');return}setBusy(true);let paths:string[]=[];if(files?.length){for(const f of Array.from(files).slice(0,5)){if(f.size>8*1024*1024){flash('Each image must be smaller than 8MB.');setBusy(false);return}const path=`${profile.id}/${crypto.randomUUID()}-${f.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error}=await supabase.storage.from('need-evidence').upload(path,f,{upsert:false});if(error){flash('Evidence upload failed: '+error.message);setBusy(false);return}paths.push(path)}}const {error}=await supabase.from('needs').insert({reporter_id:profile.id,title,description,category,state,lga,community,people_affected:Number(people),urgency,suggested_solution:solution||null,evidence:paths});if(error)flash(error.message);else onDone();setBusy(false)}return <form className="report-form" onSubmit={submit}><div className="form-note"><Shield size={18}/><span>Reports are public. Do not include private addresses, personal medical details or sensitive information about individuals.</span></div><div className="form-section"><h3>Describe the community need</h3><label>Report title<input required maxLength={110} value={title} onChange={e=>setTitle(e.target.value)} placeholder="e.g. Community borehole is not working"/></label><label>What is the need? <textarea required minLength={25} maxLength={2000} rows={4} value={description} onChange={e=>setDescription(e.target.value)} placeholder="Explain what is happening, where it is happening and how the community is affected."/></label><label>Category<select required value={category} onChange={e=>setCategory(e.target.value)}><option value="">Select a category</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select></label></div><div className="form-section"><h3>Where is the need?</h3><div className="form-grid"><label>State<select required value={state} onChange={e=>setState(e.target.value)}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label><label>Local Government Area<input required value={lga} onChange={e=>setLga(e.target.value)} placeholder="LGA"/></label></div><label>Community / neighbourhood<input required value={community} onChange={e=>setCommunity(e.target.value)} placeholder="Name of affected community"/></label><label>Estimated number of people affected<input type="number" required min="1" max="100000000" value={people} onChange={e=>setPeople(e.target.value)} placeholder="e.g. 500"/></label></div><div className="form-section"><h3>Urgency and evidence</h3><label>How urgent is this need?<select value={urgency} onChange={e=>setUrgency(e.target.value)}><option value="low">Low — important but not time-sensitive</option><option value="medium">Medium — needs attention soon</option><option value="high">High — delay may cause significant harm</option><option value="critical">Critical — immediate risk to life or safety</option></select></label><label>Suggested solution (optional)<textarea rows={2} value={solution} onChange={e=>setSolution(e.target.value)} placeholder="What could help address this need?"/></label><label className="upload-box"><Upload size={20}/><span><b>Add photographs (optional)</b><small>Up to 5 images, 8MB each. Avoid identifiable faces without consent.</small></span><input type="file" accept="image/*" multiple onChange={e=>setFiles(e.target.files)}/></label>{files?.length?<small>{files.length} file(s) selected</small>:null}</div><div className="form-actions"><button type="button" className="btn btn-outline" onClick={onCancel}>Cancel</button><button className="btn btn-primary" disabled={busy}>{busy?'Submitting…':'Submit community need'} <ArrowUpRight size={16}/></button></div></form>}
function NeedModal({need,profile,vote,votes,close}:{need:Need;profile:Profile|null;vote:(n:Need,t:VoteType)=>void;votes:Record<string,VoteType>;close:()=>void}){return <div className="modal-backdrop" onMouseDown={close}><div className="modal need-modal" onMouseDown={e=>e.stopPropagation()}><button className="modal-close" onClick={close}><X/></button><span className="category-tag">{need.category}</span><h2>{need.title}</h2><span className="need-location"><MapPin size={15}/>{need.community}, {need.lga}, {need.state}</span><p>{need.description}</p><div className="detail-grid"><div><small>People affected (estimate)</small><b>{need.people_affected.toLocaleString()}</b></div><div><small>Urgency reported</small><b>{need.urgency}</b></div><div><small>Community support</small><b>{need.support_count||0}</b></div><div><small>Challenges</small><b>{need.challenge_count||0}</b></div></div><div className="modal-status"><span className={`status-pill ${['verified','verified_qualified'].includes(need.status)?'verified':'pending'}`}>{statusLabel[need.status]}</span><small>Community votes indicate local support; they do not replace independent verification.</small></div><div className="modal-votes"><button className="btn btn-primary" onClick={()=>vote(need,'support')}><ThumbsUp size={16}/> Support this need</button><button className="btn btn-outline" onClick={()=>vote(need,'challenge')}><ThumbsDown size={16}/> Challenge report</button></div>{!profile&&<small>Sign in and verify your locality to vote.</small>}</div></div>}
function AdminPanel({profile,needs,flash,refresh}:{profile:Profile|null;needs:Need[];flash:(s:string)=>void;refresh:()=>void}){const [busy,setBusy]=useState(''),[requests,setRequests]=useState<any[]>([]),[requestsError,setRequestsError]=useState(''),[requestsLoading,setRequestsLoading]=useState(false);async function loadRequests(){
 if(!supabase||!profile||!['admin','verifier','moderator'].includes(profile.role))return;
 setRequestsLoading(true);setRequestsError('');
 const {data,error}=await supabase.from('locality_verification_requests').select('*').eq('status','pending').order('created_at',{ascending:true});
 if(error){setRequests([]);setRequestsError(error.message);setRequestsLoading(false);return}
 const rows=data||[];
 if(!rows.length){setRequests([]);setRequestsLoading(false);return}
 const ids=[...new Set(rows.map((r:any)=>r.user_id))];
 const {data:people,error:peopleError}=await supabase.from('profiles').select('id,display_name').in('id',ids);
 if(peopleError){setRequestsError('Applicant names could not be loaded: '+peopleError.message);setRequests(rows.map((r:any)=>({...r,profiles:null})))}
 else {const byId=new Map((people||[]).map((p:any)=>[p.id,p]));setRequests(rows.map((r:any)=>({...r,profiles:byId.get(r.user_id)||null})))}
 setRequestsLoading(false);
}
useEffect(()=>{loadRequests()},[profile]);async function update(id:string,status:string){if(!supabase||!profile)return;setBusy(id);const {error}=await supabase.from('needs').update({status,verification_score:status==='verified'?85:0,verified_at:status==='verified'?new Date().toISOString():null,verified_by:status==='verified'?profile.id:null}).eq('id',id);if(error)flash(error.message);else{flash('Report status updated.');refresh()}setBusy('')}async function reviewLocality(id:string,approve:boolean){if(!supabase)return;setBusy(id);const {data,error}=await supabase.rpc('review_locality_request',{p_request_id:id,p_approve:approve,p_note:approve?'Locality verified by FixIt staff.':'Unable to verify the submitted locality.'});if(error)flash(error.message);else{flash(data?.message||'Locality request reviewed.');setRequests(r=>r.filter(x=>x.id!==id))}setBusy('')}if(!profile||!['admin','verifier','moderator'].includes(profile.role))return <div className="impact-empty"><Shield size={30}/><h3>Restricted workspace</h3><p>This area is available only to authorised FixIt personnel.</p></div>;return <><PageHeading eyebrow="FIXIT OPERATIONS" title="Admin workspace" subtitle="Review reports, locality requests and manage the community needs pipeline."/><div className="admin-summary"><Stat icon={<ClipboardList/>} label="All reports" value={String(needs.length)} detail="Loaded reports"/><Stat icon={<BadgeCheck/>} label="Verified" value={String(needs.filter(n=>n.status==='verified'||n.status==='verified_qualified').length)} detail="Passed review"/></div><div className="admin-list"><h3>Locality verification requests ({requests.length})</h3>
{requestsLoading&&<p className="muted">Loading locality requests…</p>}
{requestsError&&<div className="form-note"><span>{requestsError}</span><button className="btn btn-outline" onClick={loadRequests}>Retry</button></div>}{requests.map(r=><div className="admin-row" key={r.id}><div><b>{r.profiles?.display_name||'FixIt member'} · {r.community}</b><small>{r.lga}, {r.state} · {r.evidence_note}</small></div><div className="admin-actions"><button disabled={busy===r.id} onClick={()=>reviewLocality(r.id,true)}><Check size={14}/> Approve</button><button disabled={busy===r.id} onClick={()=>reviewLocality(r.id,false)}><X size={14}/> Reject</button></div></div>)}{!requestsLoading&&!requestsError&&!requests.length&&<p className="muted">No pending locality requests.</p>}</div><div className="admin-list" style={{marginTop:16}}><h3>Reports requiring review</h3>{needs.filter(n=>['submitted','under_review'].includes(n.status)).map(n=><div className="admin-row" key={n.id}><div><b>{n.title}</b><small>{n.community}, {n.lga}, {n.state} · {n.support_count||0} support</small></div><div className="admin-actions"><button disabled={busy===n.id} onClick={()=>update(n.id,'verified')}><Check size={14}/> Verify</button><button disabled={busy===n.id} onClick={()=>update(n.id,'rejected')}><X size={14}/> Reject</button></div></div>)}{!needs.some(n=>['submitted','under_review'].includes(n.status))&&<p className="muted">No reports currently awaiting review.</p>}</div></>}
