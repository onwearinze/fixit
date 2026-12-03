import {useEffect,useMemo,useState} from 'react';
import type {ReactNode,FormEvent} from 'react';
import {supabase,configured} from './lib/supabase';
import {demoNeeds} from './lib/demo';
import {CATEGORIES,STATES} from './lib/states';
import type {Need,Profile,VoteType} from './types';
import {Activity,ArrowDownWideNarrow,ArrowUpRight,BadgeCheck,BarChart3,Check,ChevronDown,ChevronRight,ClipboardList,Compass,FileText,Filter,Flag,HandHeart,Heart,Home,LogIn,LogOut,MapPin,Menu,Plus,Search,Shield,ThumbsDown,ThumbsUp,Upload,Users,X,Zap} from 'lucide-react';

type Tab='home'|'explore'|'report'|'impact'|'profile'|'admin'|'about';
const statusLabel:Record<string,string>={submitted:'Submitted',under_review:'Under review',verified:'Verified',verified_qualified:'Verified · qualified',rejected:'Rejected',duplicate:'Duplicate',resolved:'Resolved',archived:'Archived'};
const initials=(s:string)=>s.split(' ').map(x=>x[0]).join('').slice(0,2).toUpperCase();
export default function App(){
 const [tab,setTab]=useState<Tab>('home'),[profile,setProfile]=useState<Profile|null>(null),[needs,setNeeds]=useState<Need[]>(demoNeeds),[loading,setLoading]=useState(false),[notice,setNotice]=useState(''),[query,setQuery]=useState(''),[category,setCategory]=useState('All categories'),[status,setStatus]=useState('All statuses'),[selected,setSelected]=useState<Need|null>(null),[authOpen,setAuthOpen]=useState(false),[menuOpen,setMenuOpen]=useState(false),[showReport,setShowReport]=useState(false),[votes,setVotes]=useState<Record<string,VoteType>>({});
 const [authMode,setAuthMode]=useState<'login'|'signup'>('signup');
  const [localityBusy,setLocalityBusy]=useState(false);
 useEffect(()=>{if(!supabase)return;supabase.auth.getSession().then(({data})=>{if(data.session)loadProfile(data.session.user.id)});const {data:{subscription}}=supabase.auth.onAuthStateChange((_e,s)=>{if(s)loadProfile(s.user.id);else setProfile(null)});return()=>subscription.unsubscribe()},[]);
 async function loadProfile(id:string){if(!supabase)return;const {data}=await supabase.from('profiles').select('*').eq('id',id).maybeSingle();if(data)setProfile(data as Profile)}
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
 useEffect(()=>{if(!supabase||!profile)return;supabase.from('need_votes').select('need_id,vote').eq('user_id',profile.id).then(({data})=>{if(data){const next:Record<string,VoteType>={};data.forEach((v:any)=>next[v.need_id]=v.vote);setVotes(next)}})},[profile]);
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

async function uploadProfilePhoto(file: File) {
  if (!profile || !supabase) return;
  if (!file.type.startsWith('image/')) {
    flash('Please select an image.');
    return;
  }
  if (file.size > 8 * 1024 * 1024) {
    flash('Image must not exceed 8MB.');
    return;
  }

  try {
    const ext = file.name.split('.').pop()?.toLowerCase() || 'jpg';
    const path = profile.id + '/' + Date.now() + '.' + ext;

    const { error: uploadError } = await supabase.storage
      .from('profile-photos')
      .upload(path, file, {
        upsert: true,
        contentType: file.type
      });

    if (uploadError) throw uploadError;

    const { data } = supabase.storage
      .from('profile-photos')
      .getPublicUrl(path);

    const { error: updateError } = await supabase
      .from('profiles')
      .update({ avatar_url: data.publicUrl })
      .eq('id', profile.id);

    if (updateError) throw updateError;

    await loadProfile(profile.id);
    flash('Profile photo updated successfully.');
  } catch (error) {
    flash(error instanceof Error ? error.message : 'Photo upload failed.');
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

async function castVote(n:Need,type:VoteType){if(!profile){setAuthOpen(true);return}if(!configured){flash('Voting is available after connecting the FixIt cloud backend.');return}let reason:string|undefined;let challengerPublic=false;if(type==='challenge'){reason=window.prompt('Why do you believe this report is inaccurate, duplicated or already resolved? Please provide a specific reason.')||undefined;if(!reason||reason.trim().length<30||reason.trim().length>150){flash('A challenge reason must be between 30 and 150 characters.');return}challengerPublic=window.confirm('Would you like your name shown publicly with this challenge? Choose Cancel to keep your identity private.');}const {data,error}=await supabase!.rpc('cast_need_vote',{p_need_id:n.id,p_vote_type:type,p_reason:reason||null,p_challenger_public:challengerPublic});if(error)flash(error.message);else{setVotes(v=>({...v,[n.id]:type}));flash(data?.message||'Your vote has been recorded.');loadNeeds()}}
 const openReport=()=>{if(!profile){setAuthOpen(true);flash('Create an account and verify your locality before reporting.');return}setShowReport(true);setTab('report')};
 const nav=[{id:'home' as Tab,label:'Home',icon:Home},{id:'explore' as Tab,label:'Explore',icon:Compass},{id:'report' as Tab,label:'Report a need',icon:Plus},{id:'impact' as Tab,label:'Impact',icon:HandHeart},{id:'profile' as Tab,label:'My profile',icon:Users}];
 return <div className="app-shell"><header className="topbar"><button className="brand" onClick={()=>setTab('home')}><span className="brand-mark">F<span>✓</span></span><span><b>FixIt</b><small>Let's FixIt.</small></span></button><div className="top-actions"><span className="national-tag"><span className="pulse"/> Nigeria-wide</span>{profile?<button className="avatar" onClick={()=>setTab('profile')}>{initials(profile.display_name||'FixIt User')}</button>:<button className="btn btn-outline btn-small" onClick={()=>setAuthOpen(true)}><LogIn size={15}/> Sign in</button>}<button className="mobile-menu" onClick={()=>setMenuOpen(!menuOpen)}><Menu/></button></div></header>
 <div className="layout"><aside className={`sidebar ${menuOpen?'open':''}`}><div className="side-label">WORKSPACE</div>{nav.map(item=><button key={item.id} className={`nav-item ${tab===item.id?'active':''}`} onClick={()=>{if(item.id==='report')openReport();else setTab(item.id);setMenuOpen(false)}}><item.icon size={18}/><span>{item.label}</span>{item.id==='report'&&<span className="nav-plus">+</span>}</button>)}{profile&&['admin','verifier','moderator'].includes(profile.role)&&<><div className="side-label side-label-spaced">MANAGEMENT</div><button className={`nav-item ${tab==='admin'?'active':''}`} onClick={()=>setTab('admin')}><Shield size={18}/><span>Admin workspace</span></button></>}<div className="sidebar-bottom"><div className="sidebar-callout"><div className="callout-icon"><Heart size={17}/></div><b>Every community matters.</b><p>Help make local needs visible and actionable.</p><button onClick={openReport}>Report a need <ArrowUpRight size={14}/></button></div><div className="side-foot">FIXIT FOUNDATION · NIGERIA</div></div></aside>
 <main className="main-content"><div className="mobile-greeting"><span>FIXIT COMMUNITY</span><b>Let's make things better.</b></div>{!configured&&<div className="demo-banner"><span><Activity size={16}/> Preview mode</span><p>Sample data is displayed. Connect Supabase to enable accounts, reports, voting and live data.</p></div>}
 {tab==='home'&&<><section className="hero"><div className="hero-copy"><span className="eyebrow">COMMUNITY-POWERED CHANGE</span><h1>See a need.<br/><em>Let's FixIt.</em></h1><p>Make the needs in your community visible. Bring neighbours together. Help turn shared concerns into real action.</p><div className="hero-actions"><button className="btn btn-light" onClick={openReport}><Plus size={17}/> Report a community need</button><button className="btn btn-ghost" onClick={()=>setTab('explore')}>Explore needs <ArrowUpRight size={16}/></button></div></div><div className="hero-art"><div className="hero-orbit orbit-one"/><div className="hero-orbit orbit-two"/><div className="hero-illustration"><MapPin size={48}/><span className="pin-dot">✓</span></div><div className="floating-note note-one"><Check size={14}/> Community verified</div><div className="floating-note note-two"><Heart size={14}/> Neighbours united</div></div><div className="hero-footer"><span><span className="mini-dot"/> COMMUNITY FIRST</span><span>36 STATES + FCT</span></div></section><section className="stats-grid"><Stat icon={<ClipboardList/>} label="Community needs" value={needs.length.toLocaleString()} detail="Visible reports"/><Stat icon={<BadgeCheck/>} label="Verified needs" value={needs.filter(n=>['verified','verified_qualified'].includes(n.status)).length.toLocaleString()} detail="Passed review"/><Stat icon={<HandHeart/>} label="Priority needs" value={needs.filter(n=>(n.priority_score||0)>=65).length.toLocaleString()} detail="Ready for attention"/><Stat icon={<MapPin/>} label="States & FCT" value="37" detail="National coverage"/></section><SectionTitle title="Needs gaining attention" subtitle="Explore community reports and add your local voice." action="See all needs" onAction={()=>setTab('explore')}/><NeedList needs={filtered.slice(0,3)} onSelect={setSelected} onVote={castVote} votes={votes} signedIn={!!profile}/><section className="bottom-cta"><div><span className="eyebrow">YOUR COMMUNITY. YOUR VOICE.</span><h2>Something needs fixing?</h2><p>Share what your community needs. Give others a chance to support it.</p></div><button className="btn btn-primary" onClick={openReport}>Make a report <ArrowUpRight size={16}/></button></section></>}
 {tab==='explore'&&<><PageHeading eyebrow="DISCOVER COMMUNITY NEEDS" title="Explore needs" subtitle="Find reports, see what your neighbours support and follow progress."/><div className="filter-bar"><div className="searchbox"><Search size={17}/><input placeholder="Search needs, communities or locations" value={query} onChange={e=>setQuery(e.target.value)}/></div><select value={category} onChange={e=>setCategory(e.target.value)}><option>All categories</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select><select value={status} onChange={e=>setStatus(e.target.value)}><option>All statuses</option>{Object.keys(statusLabel).map(s=><option key={s} value={s}>{statusLabel[s]}</option>)}</select></div><div className="results-row"><span>{filtered.length} reports found</span><button className="sort-btn"><ArrowDownWideNarrow size={15}/> Latest first</button></div><NeedList needs={filtered} onSelect={setSelected} onVote={castVote} votes={votes} signedIn={!!profile}/></>}
 {tab==='report'&&<><PageHeading eyebrow="COMMUNITY REPORTING" title="Report a need" subtitle="Tell Nigeria what your community needs. A clear report helps others understand and support it."/><ReportForm profile={profile} onDone={()=>{setShowReport(false);setTab('explore');loadNeeds();flash('Your community need has been submitted.')}} onCancel={()=>setTab('home')} flash={flash} /></>}
 {tab==='impact'&&<><PageHeading eyebrow="TRANSPARENCY & ACCOUNTABILITY" title="Impact tracker" subtitle="Follow needs through verification, referral, intervention and resolution."/><div className="impact-empty"><div className="impact-icon"><HandHeart size={30}/></div><h3>Impact begins with visibility.</h3><p>As FixIt projects and government referrals become active, this space will publish their milestones, funding and verified outcomes.</p><button className="btn btn-primary" onClick={()=>setTab('explore')}>Explore community needs</button></div><div className="info-strip"><Shield size={20}/><div><b>Accountability is part of the work.</b><p>FixIt will publish project budgets, funding received, progress evidence and completion records for its direct interventions.</p></div></div></>}
 {tab==='about'&&<AboutPage profile={profile} flash={flash}/>}
 {tab==='profile'&&<><PageHeading eyebrow="YOUR FIXIT ACCOUNT" title="My profile" subtitle="Your account, verified locality and community participation."/>{profile?<div className="profile-card"><div className="profile-avatar">{profile.avatar_url ? <img src={profile.avatar_url} alt="Profile photo" style={{width:"100%",height:"100%",objectFit:"cover",borderRadius:"inherit"}} /> : initials(profile.display_name)}</div>
<label style={{display:"inline-block",marginTop:"10px",cursor:"pointer"}}>
  <span className="btn btn-outline">Change profile photo</span>
  <input
    type="file"
    accept="image/*"
    style={{display:"none"}}
    onChange={(e) => {
      const file = e.target.files?.[0];
      if (file) void uploadProfilePhoto(file);
      e.currentTarget.value = "";
    }}
  />
</label><h2>{profile.display_name}</h2><p>{profile.community}, {profile.lga}, {profile.state}</p><span className={`status-pill ${profile.locality_verified?'verified':'pending'}`}>{profile.locality_verified?'Locality verified':'Locality verification pending'}</span>{!profile.locality_verified&&<div className="locality-request"><p>Voting is enabled after FixIt verifies that you live in this locality.</p><button className="btn btn-primary" onClick={requestLocality} disabled={localityBusy}>{localityBusy?'Submitting…':'Request locality verification'}</button></div>}<div className="profile-details"><div><span>Account role</span><b>{profile.role}</b></div><div><span>Voting eligibility</span><b>{profile.locality_verified?'Eligible in verified locality':'Not yet eligible'}</b></div></div><button className="btn btn-outline" onClick={editProfile}>Edit profile</button><button className="btn btn-outline" onClick={deleteAccount}>Delete my account</button><button className="btn btn-outline" onClick={signOut}><LogOut size={16}/> Sign out</button></div>:<div className="impact-empty"><div className="impact-icon"><Users size={28}/></div><h3>Join your community on FixIt</h3><p>Create an account to report needs, vote on local reports and follow progress.</p><button className="btn btn-primary" onClick={()=>setAuthOpen(true)}>Create account / Sign in</button></div>}</>}
 {tab==='admin'&&<AdminPanel profile={profile} needs={needs} flash={flash} refresh={loadNeeds}/>}
 </main></div><footer className="footer"><span>© {new Date().getFullYear()} FixIt Foundation</span><b>Let's FixIt.</b><button onClick={()=>setTab('about')}>About FixIt</button><span>Built for communities across Nigeria.</span></footer>
 {notice&&<div className="toast"><span>{notice}</span><button onClick={()=>setNotice('')}><X size={15}/></button></div>}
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

function AuthModal({onClose,onNotice}:{onClose:()=>void;onNotice:(s:string)=>void}){const [mode,setMode]=useState<'signup'|'login'>('signup'),[email,setEmail]=useState(''),[password,setPassword]=useState(''),[name,setName]=useState(''),[state,setState]=useState(''),[lga,setLga]=useState(''),[community,setCommunity]=useState(''),[busy,setBusy]=useState(false);async function submit(e:FormEvent){e.preventDefault();if(!supabase){onNotice('Connect Supabase to enable account registration.');return}setBusy(true);if(mode==='signup'){const {error}=await supabase.auth.signUp({email,password,options:{data:{display_name:name,state,lga,community}}});if(error)onNotice(error.message);else onNotice('Account created. Check your email to confirm your address.')}else{const {error}=await supabase.auth.signInWithPassword({email,password});if(error)onNotice(error.message);else onNotice('Welcome back to FixIt.')}setBusy(false);if(mode==='login')onClose()};return <div className="modal-backdrop" onMouseDown={onClose}><div className="modal auth-modal" onMouseDown={e=>e.stopPropagation()}><button className="modal-close" onClick={onClose}><X/></button><div className="modal-brand"><span className="brand-mark">F<span>✓</span></span><b>Join FixIt</b></div><h2>{mode==='signup'?'Give your community a voice.':'Welcome back.'}</h2><p>{mode==='signup'?'Create an account to report and support needs in your locality.':'Sign in to continue to your community.'}</p><form onSubmit={submit}>{mode==='signup'&&<><label>Full name<input required value={name} onChange={e=>setName(e.target.value)} placeholder="Your name"/></label><div className="form-grid"><label>State<select required value={state} onChange={e=>setState(e.target.value)}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label><label>Local Government Area<input required value={lga} onChange={e=>setLga(e.target.value)} placeholder="Your LGA"/></label></div><label>Community / neighbourhood<input required value={community} onChange={e=>setCommunity(e.target.value)} placeholder="Your community"/></label></>}<label>Email address<input type="email" required value={email} onChange={e=>setEmail(e.target.value)} placeholder="you@example.com"/></label><label>Password<input type="password" required minLength={8} value={password} onChange={e=>setPassword(e.target.value)} placeholder="At least 8 characters"/></label><button className="btn btn-primary btn-full" disabled={busy}>{busy?'Please wait…':mode==='signup'?'Create account':'Sign in'}</button></form><div className="auth-switch">{mode==='signup'?'Already have an account?':'New to FixIt?'} <button onClick={()=>setMode(mode==='signup'?'login':'signup')}>{mode==='signup'?'Sign in':'Create an account'}</button></div><small className="fine-print">By continuing, you agree to use FixIt responsibly and provide accurate community information.</small></div></div>}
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
