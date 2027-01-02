import {useEffect,useMemo,useRef,useState} from 'react';
import type {ReactNode,FormEvent} from 'react';
import {supabase,configured} from './lib/supabase';
import {fixitPrompt,fixitConfirm,fixitAlert} from './lib/dialogs';
import {FixAssistant} from './components/FixAssistant';
import {SeasonalExperience,type SeasonalTheme} from './components/SeasonalExperience';
import {demoNeeds} from './lib/demo';
import {CATEGORIES,STATES} from './lib/states';
import {DonationManagement} from './components/DonationManagement';
import type {Need,Profile,VoteType} from './types';
import {CommunityProfile,CommunityBadgeCollection,CommunityTokenCard,ProfileBadgeAvatarSelector,PublicBadge,ReportStatusHistory,ReferralAdminQueue} from './components/CommunityAccountability';
import {DailyCivicRewards} from './components/DailyCivicRewards';
import {CivicSafetyQuizAdmin} from './components/CivicSafetyQuizAdmin';
import {Leaderboards} from './components/Leaderboards';
import {FixItArena} from './components/FixItArena';
import {ProfileRewardSummary} from './components/ProfileRewardSummary';
import {WithdrawalPinSetup} from './components/WithdrawalPinSetup';
import {PushNotificationSettings} from './components/PushNotificationSettings';
import {PushAnnouncementsAdmin} from './components/PushAnnouncementsAdmin';
import {EmailAnnouncementAdmin} from './components/EmailAnnouncementAdmin';
import {AdminOperations} from './components/AdminOperations';
import {RewardsAdminControls} from './components/RewardsAdminControls';
import {MfaChallengeGate,MfaSecuritySettings} from './components/MfaSecurity';
import {PointsTransferAdmin} from './components/PointsTransferAdmin';
import {VideoGuideManager,HowItWorksPage} from './components/VideoGuideManager';
import {CompleteGuidePage,CompleteGuideAdmin} from './components/CompleteGuide';
import {AdminOverview} from './components/AdminOverview';
import {FixAIReindexAdmin} from './components/FixAIReindexAdmin';
import {FixAISocialCollectorAdmin} from './components/FixAISocialCollectorAdmin';
import {Trophy,Activity,ArrowDownWideNarrow,ArrowUpRight,BadgeCheck,BarChart3,BookOpen,Check,ChevronDown,ChevronRight,ClipboardList,Compass,FileText,Filter,Flag,HandHeart,Heart,Home,LogIn,LogOut,MapPin,Menu,Plus,Search,Share2,Shield,ThumbsDown,ThumbsUp,Upload,Users,Vote,X,Zap,Pencil,Settings,Eye,EyeOff,Layers,Sun,Moon} from 'lucide-react';

type Tab='home'|'explore'|'report'|'impact'|'voting'|'leaderboard'|'arena'|'profile'|'admin'|'about'|'howitworks'|'completeguide'|'privacy'|'cookies'|'terms';
const statusLabel:Record<string,string>={submitted:'Submitted',under_review:'Under review',verified:'Verified',verified_qualified:'Verified · qualified',rejected:'Rejected',duplicate:'Duplicate',resolved:'Resolved',archived:'Archived'};
const initials=(s:string)=>s.split(' ').map(x=>x[0]).join('').slice(0,2).toUpperCase();
const badgeAvatarFiles:Record<string,string>={Beginner:'Badge_1_Beginner_Wooden.png',Contributor:'Badge_2_Contributor_Bronze.png','Community Advocate':'Badge_3_Community_Advocate_Silver.png','Change Maker':'Badge_4_Change_Maker_Gold.png','Community Champion':'Badge_5_Community_Champion_Platinum.png',Ruby:'Badge_6_Ruby.png',Diamond:'Badge_7_Diamond.png'};
const PUBLIC_EVIDENCE_MAX_BYTES=4*1024*1024;
const SOCIAL_PREVIEW_BASE_URL=(import.meta.env.VITE_SOCIAL_PREVIEW_BASE_URL||'').trim();
function makeSocialShareUrl(kind:'report'|'poll',token:string,referralCode?:string){
 const url=new URL(SOCIAL_PREVIEW_BASE_URL||window.location.origin);
 url.searchParams.set(kind,token);
 if(referralCode)url.searchParams.set('ref',referralCode);
 url.searchParams.set('pv','3');
 if(!SOCIAL_PREVIEW_BASE_URL)url.hash=kind==='poll'?'voting':'explore';
 return url.toString();
}
function validatePublicEvidence(files:FileList|null,allowedTypes:string[]){const selected=Array.from(files||[]);if(selected.length>5)throw new Error('You can upload up to 5 evidence files.');for(const file of selected){if(file.size>PUBLIC_EVIDENCE_MAX_BYTES)throw new Error('Each public evidence file must be 4MB or smaller.');if(!allowedTypes.includes(file.type))throw new Error('Unsupported evidence format. Please use '+allowedTypes.map(x=>x.replace('image/','').replace('application/','')).join(', ')+'.');}return selected;}

function TypedHeadline() {
  const a = "See a need.";
  const b = "Let's FixIt.";
  const total = a.length + b.length;

  const [n, setN] = useState(0);
  const [reducedMotion, setReducedMotion] = useState(false);

  useEffect(() => {
    const media = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setReducedMotion(media.matches);

    update();
    media.addEventListener("change", update);

    return () => media.removeEventListener("change", update);
  }, []);

  useEffect(() => {
    if (reducedMotion) {
      setN(total);
      return;
    }

    const delay =
      n === total ? 1800 :
      n === a.length ? 700 :
      180;

    const timer = window.setTimeout(() => {
      setN(current => current >= total ? 0 : current + 1);
    }, delay);

    return () => window.clearTimeout(timer);
  }, [n, reducedMotion]);

  const complete = n === total;

  return (
    <h1 className="hero-headline" aria-label={`${a} ${b}`}>
      <span className="hero-type-line hero-type-line-one" aria-hidden="true">
        {a.slice(0, n)}
      </span>
      {!complete && n <= a.length && (
        <span className="hero-type-cursor" aria-hidden="true">|</span>
      )}
      <br />
      <em className="hero-type-line hero-type-line-two" aria-hidden="true">
        {b.slice(0, Math.max(0, n - a.length))}
      </em>
      {!complete && n > a.length && (
        <span className="hero-type-cursor" aria-hidden="true">|</span>
      )}
    </h1>
  );
}

export default function App(){

 const validTabs:Tab[]=['home','explore','report','impact','voting','leaderboard','arena','profile','admin','about','howitworks','completeguide','privacy','cookies','terms'];
 const [tab,setTabState]=useState<Tab>(()=>{const requested=window.location.hash.slice(1) as Tab;return validTabs.includes(requested)?requested:(()=>{const saved=localStorage.getItem('fixit-current-tab') as Tab;return validTabs.includes(saved)?saved:new URLSearchParams(window.location.search).has('report')?'explore':new URLSearchParams(window.location.search).has('poll')?'voting':'home'})()}),[profile,setProfile]=useState<Profile|null>(null),[needs,setNeeds]=useState<Need[]>(demoNeeds),[loading,setLoading]=useState(false),[notice,setNotice]=useState(''),[pendingShareTask,setPendingShareTask]=useState<{taskKey:'share_report'|'share_poll';sourceId:string}|null>(null),[shareTaskRetryBusy,setShareTaskRetryBusy]=useState(false),[query,setQuery]=useState(''),[category,setCategory]=useState('All categories'),[status,setStatus]=useState('All statuses'),[selected,setSelected]=useState<Need|null>(null),[authOpen,setAuthOpen]=useState(false),[menuOpen,setMenuOpen]=useState(false),[showReport,setShowReport]=useState(false),[votes,setVotes]=useState<Record<string,VoteType>>({}),[votesLoaded,setVotesLoaded]=useState(false),[challengeTarget,setChallengeTarget]=useState<Need|null>(null),[challengeReason,setChallengeReason]=useState(''),[challengeBusy,setChallengeBusy]=useState(false),[manualLocalityOpen,setManualLocalityOpen]=useState(false),[manualLocalityEvidence,setManualLocalityEvidence]=useState(''),[pendingLocalityLocation,setPendingLocalityLocation]=useState<{latitude:number;longitude:number;accuracy:number;capturedAt:string}|null>(null);
 const [profileSetupRequired,setProfileSetupRequired]=useState(false);
 useEffect(()=>{const openArena=()=>setTabState('arena');window.addEventListener('fixit-open-arena',openArena);return()=>window.removeEventListener('fixit-open-arena',openArena);},[]);
 const [interfaceStyle,setInterfaceStyle]=useState<'classic'|'glass'>(()=>localStorage.getItem('fixit-interface-style')==='glass'?'glass':'classic');
 const [colorTheme,setColorTheme]=useState<'light'|'dark'>(()=>localStorage.getItem('fixit-color-theme')==='dark'?'dark':'light');
 const toggleInterfaceStyle=()=>setInterfaceStyle(current=>{const next=current==='classic'?'glass':'classic';localStorage.setItem('fixit-interface-style',next);return next});
 const toggleColorTheme=()=>setColorTheme(current=>{const next=current==='light'?'dark':'light';localStorage.setItem('fixit-color-theme',next);return next});
 const [leaderboardView,setLeaderboardView]=useState<'civic'|'arena'>('civic');
 const [seasonalTheme,setSeasonalTheme]=useState<SeasonalTheme>(null);
 const [showFlowerSplash,setShowFlowerSplash]=useState(false);const [donateOpen,setDonateOpen]=useState(false),[donationRows,setDonationRows]=useState<any[]>([]),[donationLoadError,setDonationLoadError]=useState('');
 useEffect(()=>{if(!donateOpen||!supabase)return;let live=true;supabase.from('donation_methods').select('id,method_type,title,coin_name,network,wallet_address,bank_name,account_name,account_number,instructions').eq('is_active',true).order('sort_order').then(({data,error})=>{if(!live)return;if(error){setDonationLoadError(error.message);setDonationRows([])}else{setDonationLoadError('');setDonationRows(data||[])}});return()=>{live=false}},[donateOpen]);

 useEffect(()=>{
  if(!supabase)return;
  let live=true;
  let timer:number|undefined;

  const loadTheme=async()=>{
   const {data,error}=await supabase!
    .from('site_seasonal_themes')
    .select('theme_key,starts_at,ends_at');

   if(!live)return;

   if(error){
    console.warn('Seasonal theme:',error.message);
    timer=window.setTimeout(()=>void loadTheme(),60000);
    return;
   }

   const now=Date.now();
   const rows=data||[];
   const active=rows.find((row:any)=>
    Date.parse(row.starts_at)<=now &&
    Date.parse(row.ends_at)>now
   );

   setSeasonalTheme(
    active?.theme_key==='christmas-2026'?'christmas':
    active?.theme_key==='new-year-2027'?'new-year':null
   );

   const next=rows.flatMap((row:any)=>[
    Date.parse(row.starts_at),Date.parse(row.ends_at)
   ]).filter((time:number)=>Number.isFinite(time)&&time>now)
    .sort((a:number,b:number)=>a-b)[0];

   timer=window.setTimeout(
    ()=>void loadTheme(),
    next?Math.max(250,next-now+100):3600000
   );
  };

  void loadTheme();

  return()=>{
   live=false;
   if(timer!==undefined)window.clearTimeout(timer);
  };
 },[]);

 useEffect(()=>{
  if(!profile?.id||!supabase)return;
  let live=true;
  let timer:number|undefined;

  supabase.rpc('claim_daily_flower_splash').then(({data,error})=>{
   if(!live)return;
   if(error){
    console.warn('Daily flower splash:',error.message);
    return;
   }
   if(data===true){
    setShowFlowerSplash(true);
    timer=window.setTimeout(()=>setShowFlowerSplash(false),3400);
   }
  });

  return()=>{
   live=false;
   if(timer!==undefined)window.clearTimeout(timer);
  };
 },[profile?.id]);

 const setTab=(next:Tab)=>{if(next===tab)return;setTabState(next);localStorage.setItem('fixit-current-tab',next);const url=new URL(window.location.href);url.hash=next;window.history.pushState({...window.history.state,fixitTab:next},'',url.toString())};
 useEffect(()=>{window.history.replaceState({...window.history.state,fixitTab:tab},'',window.location.href)},[]);
 useEffect(()=>{const sync=()=>{const stateTab=(window.history.state as {fixitTab?:Tab}|null)?.fixitTab;const requested=(stateTab||window.location.hash.slice(1)) as Tab;if(validTabs.includes(requested)){setTabState(requested);localStorage.setItem('fixit-current-tab',requested)}};window.addEventListener('popstate',sync);window.addEventListener('hashchange',sync);return()=>{window.removeEventListener('popstate',sync);window.removeEventListener('hashchange',sync)}},[]);
 const [authMode,setAuthMode]=useState<'login'|'signup'>('signup'),[passwordRecovery,setPasswordRecovery]=useState(false);
 useEffect(()=>{let live=true;const params=new URLSearchParams(window.location.search);const oauthError=params.get('error_description')||params.get('error')||'';if(/FIXIT_DELETED_EMAIL_COOLDOWN/i.test(oauthError)){setNotice('You cannot sign up with this Google account.');const clean=new URL(window.location.href);clean.searchParams.delete('error');clean.searchParams.delete('error_description');window.history.replaceState(window.history.state,'',clean.toString());}if(params.get('auth')==='login'&&supabase){void supabase.auth.getSession().then(({data})=>{if(!live||data.session)return;setAuthMode('login');setAuthOpen(true)});}else if(params.get('auth')==='login'){setAuthMode('login');setAuthOpen(true)}return()=>{live=false}},[]);
 const [cookieChoice,setCookieChoice]=useState<string>(()=>localStorage.getItem('fixit-cookie-choice')||'');
 const [tourOpen,setTourOpen]=useState(false),[tourPickerOpen,setTourPickerOpen]=useState(false),[tourId,setTourId]=useState('welcome'),[tourStep,setTourStep]=useState(0),[tourRect,setTourRect]=useState<{top:number;left:number;width:number;height:number}|null>(null);
 const [tourPromptDismissed,setTourPromptDismissed]=useState(()=>localStorage.getItem('fixit-tour-prompt-dismissed')==='1');
 const tourGuides=[
  {id:'welcome',title:'Welcome to FixIt 9ja',tab:'home' as Tab,steps:[
   {tab:'home' as Tab,title:'Welcome to FixIt 9ja',body:'FixIt helps communities make local needs visible, bring residents together and follow issues through to action.'},
   {tab:'explore' as Tab,title:'Explore community needs',body:'Browse reports from communities across Nigeria. Search by issue, community, LGA or state, then open a report to understand its details and progress.'},
   {tab:'impact' as Tab,title:'Follow community impact',body:'The Impact area tracks community intervention projects, funding information, project status and dated progress updates published by authorised administrators.'},
   {tab:'voting' as Tab,title:'Participate in civic voting',body:'Take part in eligible mock elections and public-issue polls. These are independent civic research exercises, not official elections.'}
  ]},
  {id:'locality',title:'Get your locality verified',tab:'profile' as Tab,steps:[
   {tab:'profile' as Tab,title:'Check your residence details',body:'Open My profile and confirm that your state, Local Government Area and community accurately describe where you live. Do not select a place simply because you are visiting.'},
   {tab:'profile' as Tab,title:'Request locality verification',body:'Choose Request locality verification. Allow device location when prompted so FixIt can compare your current GPS location with the locality you declared. If GPS is unavailable or a check needs review, provide the requested explanation for manual assessment.'},
   {tab:'profile' as Tab,title:'Understand verification',body:'A successful match may verify automatically. Other requests may require admin review. Verification establishes geographic eligibility; it does not automatically prove the accuracy of every report you submit.'}
  ]},
  {id:'report',title:'Submit a community report',tab:'report' as Tab,steps:[
   {tab:'report' as Tab,title:'Start with a genuine public need',body:'After locality verification, open Report a need. Choose the category that best describes the issue and give the report a clear, specific title.'},
   {tab:'report' as Tab,title:'Describe the problem clearly',body:'Explain what is happening, where it is happening, who is affected and how urgent it is. Add a realistic estimate of people affected and suggest a solution where useful.'},
   {tab:'report' as Tab,title:'Add evidence and submit',body:'Upload relevant photographs or supporting evidence where available. Avoid exposing private information or identifiable people without appropriate consent. Review your details before submitting.'}
  ]},
  {id:'voting',title:'Participate in voting activities',tab:'voting' as Tab,steps:[
   {tab:'voting' as Tab,title:'Find an eligible poll',body:'Open Voting to browse published mock elections and public-issue polls. Each poll shows its geographic scope and opening and closing dates. Your verified locality must match the poll rules.'},
   {tab:'voting' as Tab,title:'Cast your ballot once',body:'Review the candidates or options, select your choice and confirm. Each eligible account can submit one ballot per poll. Your individual choice is private.'},
   {tab:'voting' as Tab,title:'Read the live results',body:'After you vote, the ballot is replaced by aggregated live results, ranked from the highest to lowest vote count. Small demographic or geographic groups may be suppressed to protect privacy. Results describe FixIt participants, not the entire Nigerian population.'}
  ]},
  {id:'participation',title:'Support, challenge and assess claims',tab:'explore' as Tab,steps:[
   {tab:'explore' as Tab,title:'Find reports in your locality',body:'Open Explore and review reports affecting your community, LGA or state. Read the description, location, status and available evidence before taking action.'},
   {tab:'explore' as Tab,title:'Support or challenge responsibly',body:'Support a genuine need that deserves attention. If a report is inaccurate, duplicated, misleading or already resolved, challenge it with a clear reason. Challenges must be evidence-minded, not personal or retaliatory.'},
   {tab:'explore' as Tab,title:'Assess Government Representative claims',body:'Where an approved Government Representative has published a claim or response on a report, eligible locality-verified residents can assess it as True, False or No evidence. Review the statement and evidence before submitting your assessment.'}
  ]},
  {id:'profile',title:'Explore every part of your profile',tab:'profile' as Tab,steps:[
   {tab:'profile' as Tab,title:'Your public FixIt ID',body:'Your public FixIt ID is a shareable member identifier. Other members can use it to send you internal FixIt points. It does not reveal your email, phone number or private account ID.'},
   {tab:'profile' as Tab,title:'Points, rewards and transfers',body:'Your profile shows points earned through platform activities, qualifying reward points, points received by transfer and your current balance. Point transfers are internal FixIt ledger transactions; points are not cash or cryptocurrency.'},
   {tab:'profile' as Tab,title:'Referral code and link',body:'Share your personal referral code or link. You earn three points when a referred user reaches LGA or Community verification. Referral qualification and any fraud-related revocation follow the published programme rules.'},
   {tab:'profile' as Tab,title:'Withdrawal PIN and account security',body:'Use the Security & rewards area to set up or manage your Withdrawal PIN where the feature is available. Keep your PIN private. Never share it with another member or anyone claiming to be FixIt support.'},
   {tab:'profile' as Tab,title:'FixIt Token and Solana wallet',body:'The FixIt Token area is informational and reserved for possible future development. A Solana wallet connection and on-chain functionality are being explored; wallet connection is not currently available. No token has been issued, and no value, transferability, redemption or financial return is promised.'},
   {tab:'profile' as Tab,title:'Profile details and other tools',body:'Your profile also shows locality verification status, account role, optional gender information, notifications, recent points activity, badges and account controls. Keep your residence details accurate and follow the applicable profile-editing and reverification rules.'}
  ]}
 ];
 const activeGuide=tourGuides.find(g=>g.id===tourId)||tourGuides[0];
 useEffect(()=>{if(!tourOpen){setTourRect(null);return}const timer=window.setTimeout(()=>{const tabName=activeGuide.steps[tourStep]?.tab||'home';const selectors:Record<string,string>={home:'.hero',explore:'.filter-bar',report:'.report-form',impact:'.impact-tracker',voting:'[data-tour-anchor=\"voting\"]',profile:'.profile-dashboard'};const target=document.querySelector(selectors[tabName]||'main.main-content') as HTMLElement|null;const node=target||document.querySelector('main.main-content') as HTMLElement|null;if(!node){setTourRect(null);return}node.scrollIntoView({behavior:'smooth',block:'center'});const r=node.getBoundingClientRect();setTourRect({top:r.top,left:r.left,width:r.width,height:r.height})},180);return()=>window.clearTimeout(timer)},[tourOpen,tourStep,tab,tourId]);
 const showGuide=(id:string)=>{const guide=tourGuides.find(g=>g.id===id);if(!guide)return;setTourId(id);setTourStep(0);setTourPickerOpen(false);setTourOpen(true);setTab(guide.steps[0].tab);};
 const startTour=()=>setTourPickerOpen(true);
 const closeTour=()=>{setTourOpen(false);if(tourId==='welcome')localStorage.setItem('fixit-first-tour-seen','1')};
 const advanceTour=(direction:number)=>{const next=tourStep+direction;if(next<0)return;if(next>=activeGuide.steps.length){closeTour();return}setTourStep(next);setTab(activeGuide.steps[next].tab)};


 const autoLocalityCheck=useRef<Set<string>>(new Set());
  const [localityBusy,setLocalityBusy]=useState(false);
 const [autoSignOutOnClose,setAutoSignOutOnClose]=useState(
  ()=>localStorage.getItem('fixit-auto-signout-on-close')==='true'
 );
 const [photoUrl,setPhotoUrl]=useState(''),[photoSize,setPhotoSize]=useState<{width:number;height:number}|null>(null),[photoZoom,setPhotoZoom]=useState(1),[photoX,setPhotoX]=useState(0),[photoY,setPhotoY]=useState(0),[photoBusy,setPhotoBusy]=useState(false),[profileEditOpen,setProfileEditOpen]=useState(false),[profileEditWarningOpen,setProfileEditWarningOpen]=useState(false);
 useEffect(()=>{
  if(!supabase)return;
  let live=true;
  let sessionGeneration=0;
  let activeUserId:string|null=null;
  let pendingUserId:string|null=null;
  let scheduled:number|undefined;
  const queueSession=(session:any)=>{
   if(!session){
    sessionGeneration++;
    if(scheduled!==undefined)window.clearTimeout(scheduled);
    scheduled=undefined;pendingUserId=null;activeUserId=null;
    if(live)setProfile(null);
    return;
   }
   const userId=session.user.id as string;
   if(userId===activeUserId||userId===pendingUserId)return;
   sessionGeneration++;
   const generation=sessionGeneration;
   pendingUserId=userId;
   if(scheduled!==undefined)window.clearTimeout(scheduled);
   // Defer Supabase RPC/profile work until the auth callback has returned.
   scheduled=window.setTimeout(()=>{
    scheduled=undefined;
    void (async()=>{
     try{
      if(!live||generation!==sessionGeneration)return;
      const verified=await claimDeviceInstallation();
      if(!live||generation!==sessionGeneration)return;
      if(verified){const pendingReferral=localStorage.getItem('fixit-pending-referral-code');if(pendingReferral&&supabase){const {error:referralError}=await supabase.rpc('claim_my_referral_code',{p_code:pendingReferral});localStorage.removeItem('fixit-pending-referral-code');if(referralError&&!/already applied|only during new account registration/i.test(referralError.message))flash(referralError.message)}await loadProfile(userId);if(live&&generation===sessionGeneration)activeUserId=userId;}
     }finally{if(pendingUserId===userId)pendingUserId=null;}
    })();
   },0);
  };


  const signOutMarker='fixit-signout-on-next-open';
   const markSignOutOnClose=()=>{
    if(localStorage.getItem('fixit-auto-signout-on-close')==='true'){
     localStorage.setItem(signOutMarker,'1');
    }
   };
   window.addEventListener('pagehide',markSignOutOnClose);
   const {data:{subscription}}=supabase.auth.onAuthStateChange((event,session)=>{
   if(event==='INITIAL_SESSION'){
     const requested=new URLSearchParams(window.location.search).get('auth');
     const returningVisitor=localStorage.getItem('fixit-visitor-seen')==='1';
     // Record every completed initial visit, including visits that restore a signed-in session.
     // The first unauthenticated visit gets sign-up; later unauthenticated visits get sign-in.
     localStorage.setItem('fixit-visitor-seen','1');
     if(session&&localStorage.getItem('fixit-auto-signout-on-close')==='true'&&
        localStorage.getItem('fixit-signout-on-next-open')==='1'){
       localStorage.removeItem('fixit-signout-on-next-open');
       queueSession(null);
       setAuthMode(requested==='login'?'login':returningVisitor?'login':'signup');
       setAuthOpen(true);
       window.setTimeout(()=>{void supabase!.auth.signOut()},0);
       return;
     }
     if(!session){
       setAuthMode(requested==='login'?'login':returningVisitor?'login':'signup');
       setAuthOpen(true);
     }else{
       setAuthOpen(false);
     }
   }else if(event==='PASSWORD_RECOVERY'){
     setPasswordRecovery(true);
     setAuthOpen(true);
   }else if(session){
     setAuthOpen(false);
   }
   queueSession(session);
  });
  return()=>{
   live=false;
   sessionGeneration++;
   if(scheduled!==undefined)window.clearTimeout(scheduled);

   window.removeEventListener('pagehide',markSignOutOnClose);subscription.unsubscribe();
  };
 },[]);
 useEffect(()=>{if(!supabase)return;const retry=async()=>{const {data}=await supabase!.auth.getSession();if(!data.session)return;let key=localStorage.getItem('fixit-installation-id');if(!key){key=crypto.randomUUID();localStorage.setItem('fixit-installation-id',key)}const {error}=await supabase!.rpc('claim_device_installation',{p_device_key:key});if(error&&/already associated with another FixIt account/i.test(error.message)){await supabase!.auth.signOut();setProfile(null);flash(error.message);}};window.addEventListener('online',retry);return()=>window.removeEventListener('online',retry)},[]);
 async function claimDeviceInstallation():Promise<boolean>{if(!supabase)return false;try{let key=localStorage.getItem('fixit-installation-id');if(!key){key=crypto.randomUUID();localStorage.setItem('fixit-installation-id',key)}const {error}=await supabase.rpc('claim_device_installation',{p_device_key:key});if(!error)return true;const message=error.message||'Device verification failed.';if(/already associated with another FixIt account/i.test(message)){await supabase.auth.signOut();setProfile(null);flash(message);return false;}if(!navigator.onLine||/network|fetch|timeout|temporar|failed to fetch|connection/i.test(message)){flash('Your FixIt session has been preserved. Device verification will retry when your connection returns.');return true;}flash('We could not complete device verification. Your sign-in has been preserved; please try again shortly.');return true;}catch(error){const message=error instanceof Error?error.message:'Device verification could not be completed.';if(/already associated with another FixIt account/i.test(message)){await supabase.auth.signOut();setProfile(null);flash(message);return false;}flash('Your FixIt session has been preserved. Device verification will retry when your connection returns.');return true;}}
 async function loadProfile(id:string){if(!supabase)return;const {data}=await supabase.from('profiles').select('*').eq('id',id).maybeSingle();if(data){const [{data:demographic},{data:birthDate}]=await Promise.all([supabase.from('profile_demographics').select('gender').eq('user_id',id).maybeSingle(),supabase.rpc('get_my_date_of_birth')]);let avatarUrl:string|null=null;if(data.avatar_url){const {data:signed}=await supabase.storage.from('profile-photos').createSignedUrl(data.avatar_url,3600);avatarUrl=signed?.signedUrl||null;}const next={...data,avatar_path:data.avatar_url,avatar_url:avatarUrl,gender:demographic?.gender||null,date_of_birth:birthDate||null} as Profile;setProfile(next);window.dispatchEvent(new Event('fixit-rewards-refresh'));if(!String(data.state||'').trim()||!String(data.lga||'').trim()||!String(data.community||'').trim()){setProfileSetupRequired(true);setProfileEditOpen(true)}}}
 useEffect(()=>{
  if(!supabase||!profile?.id)return;
  const pageKey=tab==='about'?'about':tab==='explore'?'explore':tab==='completeguide'?'completeguide':null;
  if(!pageKey)return;
  let live=true;
  void supabase.rpc('record_daily_civic_page_visit',{p_page_key:pageKey}).then(({error})=>{
   if(!live)return;
   if(!error)window.dispatchEvent(new Event('fixit-rewards-refresh'));
  });
  return()=>{live=false};
 },[tab,profile?.id]);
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
 useEffect(()=>{
  if(!supabase||!profile?.id)return;
  let live=true;
  void supabase.rpc('claim_daily_visit_points').then(({data,error})=>{
   if(!live)return;
   if(error){console.warn('Daily participation reward:',error.message);return;}
   if(data?.awarded)flash(data.message||'You earned 5 qualifying FixIt points for today.');
   window.dispatchEvent(new Event('fixit-rewards-refresh'));
  });
  return()=>{live=false};
 },[profile?.id]);
 useEffect(()=>{loadNeeds()},[]);
 useEffect(()=>{if(!supabase||tab!=='explore')return;const term=query.trim();if(term.length<2){void loadNeeds();return}let live=true;const timer=window.setTimeout(async()=>{const {data,error}=await supabase!.rpc('fixit_search',{p_query:term});if(!live)return;if(error){flash(error.message);return}const rows=(data?.reports||[]) as Need[];setNeeds(rows)},350);return()=>{live=false;window.clearTimeout(timer)}},[query,tab]);
 useEffect(()=>{const handler=(e:Event)=>{const kind=(e as CustomEvent).detail;setTab(kind==='cookies'?'cookies':kind==='terms'?'terms':'privacy')};window.addEventListener('fixit-open-policy',handler);return()=>window.removeEventListener('fixit-open-policy',handler)},[]);
 useEffect(()=>{const filter=()=>setCategory('Education');const openReport=(e:Event)=>{const id=String((e as CustomEvent).detail?.reportId||'');const found=needs.find(n=>n.id===id);if(found)setSelected(found)};window.addEventListener('fixit-filter-explore-category',filter);window.addEventListener('fixit-open-report-detail',openReport);return()=>{window.removeEventListener('fixit-filter-explore-category',filter);window.removeEventListener('fixit-open-report-detail',openReport)}},[needs]);
 useEffect(()=>{if(!supabase||!profile){setVotesLoaded(false);return}setVotesLoaded(false);supabase.from('need_votes').select('need_id,vote').eq('user_id',profile.id).then(({data,error})=>{if(!error&&data){const next:Record<string,VoteType>={};data.forEach((v:any)=>next[v.need_id]=v.vote);setVotes(next)}setVotesLoaded(true)})},[profile?.id]);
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
 // Once per Nigeria-local calendar day, ask for a fresh GPS fix for LGA-verified members.
 // This calls a dedicated RPC that can only upgrade to community verification; a failed match never downgrades or opens a manual case.
 useEffect(()=>{
  if(!supabase||!profile?.id||!profile.locality_verified||profile.locality_verification_level!=='lga'||!('geolocation' in navigator))return;
  const day=new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Lagos'}).format(new Date());
  const key=`fixit-lga-community-recheck:${profile.id}:${day}`;
  if(localStorage.getItem(key)==='done')return;
  let cancelled=false;
  const timer=window.setTimeout(async()=>{
   try{
    const pos=await new Promise<GeolocationPosition>((resolve,reject)=>navigator.geolocation.getCurrentPosition(resolve,reject,{enableHighAccuracy:true,timeout:15000,maximumAge:0}));
    if(cancelled)return;
    const {data,error}=await supabase!.rpc('recheck_lga_community_verification',{p_latitude:pos.coords.latitude,p_longitude:pos.coords.longitude,p_accuracy_m:pos.coords.accuracy,p_location_captured_at:new Date(pos.timestamp).toISOString()});
    if(cancelled)return;
    if(error)throw error;
    localStorage.setItem(key,'done');
    if(data?.upgraded){await loadProfile(profile.id);flash('Your GPS location now confirms your community. Your verification has been upgraded automatically.');}
   }catch{/* Permission denial or an inconclusive fix leaves the existing LGA verification unchanged. Retry on the next login/day. */}
  },1200);
  return()=>{cancelled=true;window.clearTimeout(timer)};
 },[profile?.id,profile?.locality_verified,profile?.locality_verification_level]);

 const filtered=useMemo(()=>needs.filter(n=>(status==='All statuses'?n.status!=='rejected':n.status===status)&&(category==='All categories'||n.category===category)&&(`${n.title} ${n.description} ${n.community} ${n.lga} ${n.state}`).toLowerCase().includes(query.toLowerCase())),[needs,category,status,query]);
 const exploreGroups=useMemo(()=>{const matches=filtered;const same=(a:string|null|undefined,b:string|null|undefined)=>String(a||'').trim().toLowerCase()===String(b||'').trim().toLowerCase();if(!profile)return {eligible:[] as Need[],state:[] as Need[],other:matches};const state=matches.filter(n=>same(n.state,profile.state));const other=matches.filter(n=>!same(n.state,profile.state));if(!profile.locality_verified)return {eligible:[] as Need[],state,other};const eligible=matches.filter(n=>{const scope=n.locality_scope||'community';if(scope==='state')return same(n.state,profile.state);if(scope==='lga')return same(n.state,profile.state)&&same(n.lga,profile.lga);return same(n.state,profile.state)&&same(n.lga,profile.lga)&&same(n.community,profile.community)});return {eligible,state:state.filter(n=>!eligible.some(e=>e.id===n.id)),other};},[filtered,profile?.id,profile?.locality_verified,profile?.state,profile?.lga,profile?.community,votes]);
 const exploreDisplay=exploreGroups.eligible.length?exploreGroups.eligible:exploreGroups.state.length?exploreGroups.state:exploreGroups.other;
  function flash(s:string){setNotice(s);window.setTimeout(()=>setNotice(''),4500)}
  async function getReferralCodeForShare(){
   if(!profile||!supabase)throw new Error('Sign in to share FixIt links with your personal referral code.');
   const {data,error}=await supabase.rpc('get_my_referral_summary');
   if(error)throw new Error(`Your referral link could not be prepared: ${error.message}`);
   const summary=Array.isArray(data)?data[0]:data;
   const code=String(summary?.referral_code||'').trim();
   if(!code)throw new Error('Your personal referral code is not available yet. Please refresh your profile and try again.');
   return code;
  }
  async function getAttributedShareUrl(kind:'report'|'poll',token:string){
   const referralCode=await getReferralCodeForShare();
   return makeSocialShareUrl(kind,token,referralCode);
  }
  async function recordShareTask(taskKey:'share_report'|'share_poll',sourceId:string){
   if(!supabase||!profile)return;
   try{
    const {data,error}=await supabase.rpc('record_daily_civic_share',{p_task_key:taskKey,p_source_id:sourceId});
    if(error)throw error;
    if(data?.success&&data?.completed){
     setPendingShareTask(null);
     window.dispatchEvent(new Event('fixit-rewards-refresh'));
     flash(data.points_awarded>0?`Share task completed. +${data.points_awarded} points.`:'Your share task is recorded.');
    }else if(data?.success===false||data?.completed===false){
     setPendingShareTask(null);
     flash(data?.message||'Your link was shared, but this share is not one of today’s assigned civic tasks.');
    }else{
     setPendingShareTask({taskKey,sourceId});
     flash('Your link was shared, but FixIt could not confirm the task. Tap Retry to record it.');
    }
   }catch(error){
    setPendingShareTask({taskKey,sourceId});
    flash(`Your link was shared, but task recording failed. ${error instanceof Error?error.message:'Please retry.'}`);
   }
  }
  async function retryShareTask(){
   if(!pendingShareTask||shareTaskRetryBusy)return;
   setShareTaskRetryBusy(true);
   try{await recordShareTask(pendingShareTask.taskKey,pendingShareTask.sourceId)}finally{setShareTaskRetryBusy(false)}
  }
  async function shareSection(page:'report'|'impact'|'howitworks'|'completeguide'|'about'){
   const titles={report:'Report a Need | FixIt 9ja',impact:'Impact | FixIt 9ja',howitworks:'How It Works | FixIt 9ja',completeguide:'Complete Guide | FixIt 9ja',about:'About FixIt 9ja'};
   try{
    const referralCode=await getReferralCodeForShare();
    const url=new URL(SOCIAL_PREVIEW_BASE_URL||'https://share.fixit9ja.org');
    url.searchParams.set('page',page);url.searchParams.set('ref',referralCode);
    if(navigator.share)await navigator.share({title:titles[page],url:url.toString()});
    else{await navigator.clipboard.writeText(url.toString());flash('Section link copied with your referral code.');}
   }catch(error){
    if(error instanceof Error&&error.name==='AbortError')return;
    if(error instanceof Error&&error.message.startsWith('Sign in')){flash(error.message);return;}
    try{
     const referralCode=await getReferralCodeForShare();
     const url=new URL(SOCIAL_PREVIEW_BASE_URL||'https://share.fixit9ja.org');url.searchParams.set('page',page);url.searchParams.set('ref',referralCode);
     await navigator.clipboard.writeText(url.toString());flash('Section link copied with your referral code.');
    }catch(fallbackError){flash(fallbackError instanceof Error?fallbackError.message:'Unable to share or copy this section link.');}
   }
  }
  async function shareReport(n:Need){
   if(!n.share_token){flash('This report does not yet have a share link. Please refresh and try again.');return;}
   let shareUrl:string;
   try{shareUrl=await getAttributedShareUrl('report',n.share_token)}catch(error){flash(error instanceof Error?error.message:'Your referral link could not be prepared.');return;}
   let shared=false;
   try{
    if(navigator.share){await navigator.share({title:n.title,url:shareUrl});shared=true;}
    else{await navigator.clipboard.writeText(shareUrl);shared=true;flash('Report link copied with your referral code.');}
   }catch(error){
    if(error instanceof Error&&error.name==='AbortError')return;
    try{await navigator.clipboard.writeText(shareUrl);shared=true;flash('Report link copied with your referral code.');}
    catch{flash('Unable to share or copy this report link.');}
   }
   if(shared)await recordShareTask('share_report',n.id);
  }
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
  try{
  let {data,error}=await supabase.rpc('submit_locality_location_request',{
 p_evidence_note:'',
 p_latitude:location?.latitude??null,
 p_longitude:location?.longitude??null,
 p_accuracy_m:location?.accuracy??null,
 p_location_captured_at:location?.capturedAt??null
});
if(error)throw error;
if(data?.manual_explanation_required){
 setPendingLocalityLocation(location);
 setManualLocalityEvidence('');
 setManualLocalityOpen(true);
 return;
}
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
    flash('Image must not exceed 4MB.');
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
    const { error: updateError } = await supabase.rpc('set_my_avatar', { p_avatar_url: path });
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
  if (!profile || !supabase || !profile.avatar_path || photoBusy) return;
  if (!await fixitConfirm('Remove your profile photo?')) return;
  setPhotoBusy(true);
  try {
    const path = profile.avatar_path;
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

  const confirmed = await fixitConfirm(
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

function editProfile() {
  if (!profile) return;
  const lastEdit=profile.last_profile_edit_at;
  if(lastEdit){const elapsed=Date.now()-new Date(lastEdit).getTime();const cooldown=180*86400000;if(elapsed<cooldown){const days=Math.ceil((cooldown-elapsed)/86400000);flash('Your profile is locked. You can edit it again in '+days+' days.');return}}
  setProfileEditWarningOpen(true);
}


async function editGender() {
  if (!profile || !supabase) return;
  const current = profile.gender === 'male' ? 'Male' : profile.gender === 'female' ? 'Female' : profile.gender === 'prefer_not_to_say' ? 'Prefer not to say' : '';
  const input = await fixitPrompt('Choose or enter your gender preference. Leave blank to remove this information.', current, {title:'Update gender',label:'Gender',placeholder:'Male, Female, or Prefer not to say'});
  if (input === null) return;
  const value = input.trim().toLowerCase();
  const gender = value === 'male' ? 'male' : value === 'female' ? 'female' : ['prefer not to say','prefer_not_to_say'].includes(value) ? 'prefer_not_to_say' : value === '' ? null : undefined;
  if (gender === undefined) { flash('Choose Male, Female, or Prefer not to say.'); return; }
  const {error} = await supabase.rpc('set_my_gender',{p_gender:gender});
  if (error) { flash(error.message); return; }
  await loadProfile(profile.id);
  flash('Gender preference updated. It does not affect locality verification or voting eligibility.');
}

async function editDateOfBirth() {
  if (!profile || !supabase) return;
  const current = profile.date_of_birth || '';
  const input = await fixitPrompt('This information is private and is not displayed on your public profile.', current, {title:'Date of birth',label:'Select your date of birth',inputType:'date',helpText:'Choose your date using the date selector. You do not need to type it.'});
  if (input === null) return;
  const value = input.trim();
  if (value && !/^\d{4}-\d{2}-\d{2}$/.test(value)) { flash('Enter your date of birth in YYYY-MM-DD format.'); return; }
  const {error} = await supabase.rpc('set_my_date_of_birth',{p_date_of_birth:value||null});
  if (error) { flash(error.message); return; }
  await loadProfile(profile.id);
  flash(value?'Date of birth saved privately.':'Date of birth removed.');
}

async function castVote(n:Need,type:VoteType){if(!profile){setAuthOpen(true);return}if(!configured){flash('Voting is available after connecting the FixIt cloud backend.');return}if(type==='challenge'){setChallengeTarget(n);setChallengeReason('');return}const {data,error}=await supabase!.rpc('cast_need_vote',{p_need_id:n.id,p_vote_type:type,p_reason:null,p_challenger_public:false});if(error)flash(error.message);else{setVotes(v=>({...v,[n.id]:type}));flash(data?.message||'Your vote has been recorded.');window.dispatchEvent(new Event('fixit-rewards-refresh'));loadNeeds()}}
 async function submitChallenge(){if(!challengeTarget||challengeBusy)return;const reason=challengeReason.trim();if(reason.length<30||reason.length>150){flash('A challenge reason must be between 30 and 150 characters.');return}setChallengeBusy(true);const {data,error}=await supabase!.rpc('cast_need_vote',{p_need_id:challengeTarget.id,p_vote_type:'challenge',p_reason:reason,p_challenger_public:false});setChallengeBusy(false);if(error){flash(error.message);return}setVotes(v=>({...v,[challengeTarget.id]:'challenge'}));setChallengeTarget(null);setChallengeReason('');flash(data?.message||'Your challenge has been recorded.');window.dispatchEvent(new Event('fixit-rewards-refresh'));loadNeeds()}
 async function submitManualLocalityEvidence(){if(!supabase||!profile)return;const evidence=manualLocalityEvidence.trim();if(evidence.length<10||evidence.length>1000){flash('Please provide an explanation between 10 and 1,000 characters.');return}setLocalityBusy(true);const {data,error}=await supabase.rpc('submit_locality_location_request',{p_evidence_note:evidence,p_latitude:pendingLocalityLocation?.latitude??null,p_longitude:pendingLocalityLocation?.longitude??null,p_accuracy_m:pendingLocalityLocation?.accuracy??null,p_location_captured_at:pendingLocalityLocation?.capturedAt??null});setLocalityBusy(false);if(error){flash(error.message);return}setManualLocalityOpen(false);setPendingLocalityLocation(null);await loadProfile(profile.id);flash(data?.message||'Your locality explanation has been submitted for review.')}
 const openReport=()=>{if(!profile){setAuthOpen(true);flash('Create an account and verify your locality before reporting.');return}setShowReport(true);setTab('report')};
 const nav=[{id:'home' as Tab,label:'Home',icon:Home},{id:'explore' as Tab,label:'Explore',icon:Compass},{id:'report' as Tab,label:'Report a need',icon:Plus},{id:'impact' as Tab,label:'Impact',icon:HandHeart},{id:'voting' as Tab,label:'Voting',icon:Vote},{id:'leaderboard' as Tab,label:'Leaderboard',icon:Trophy},{id:'arena' as Tab,label:'FixIt Arena',icon:Zap},{id:'profile' as Tab,label:'My profile',icon:Users}];
 return <div className={`app-shell ${interfaceStyle==='glass'?'ui-glass':''} ${colorTheme==='dark'?'theme-dark':''} ${seasonalTheme?`seasonal-${seasonalTheme}`:''}`} data-interface-style={interfaceStyle} data-color-theme={colorTheme}><header className="topbar"><button className="brand" onClick={()=>setTab('home')}><img className="brand-mark" src={`${import.meta.env.BASE_URL}fixit-logo.png`} alt="FixIt logo" /><span><b>FixIt</b><small>Let's FixIt.</small></span></button><div className="top-actions"><span className="national-tag"><span className="pulse"/> Nigeria-wide</span>{profile?<button className={`avatar ${profile.avatar_badge?'badge-avatar':''}`} onClick={()=>setTab('profile')} aria-label="Open my profile">{profile.avatar_badge?<img src={`${import.meta.env.BASE_URL}assets/badges/${badgeAvatarFiles[profile.avatar_badge]}`} alt="Earned badge avatar"/>:profile.avatar_url?<img src={profile.avatar_url} alt=""/>:initials(profile.display_name||'FixIt User')}</button>:<button className="btn btn-outline btn-small" onClick={()=>{setAuthMode('login');setAuthOpen(true)}}><LogIn size={15}/> Sign in</button>}<button className="mobile-menu" onClick={()=>setMenuOpen(!menuOpen)}><Menu/></button></div></header>
 <SeasonalExperience theme={seasonalTheme} showFlowers={showFlowerSplash}/>
 <div className="layout"><aside className={`sidebar ${menuOpen?'open':''}`}><button type="button" className="sidebar-close" onClick={()=>setMenuOpen(false)} aria-label="Close navigation menu"><X size={19}/></button><div className="side-label">WORKSPACE</div>{nav.map(item=><button key={item.id} className={`nav-item ${tab===item.id?'active':''}`} onClick={()=>{if(item.id==='report')openReport();else setTab(item.id);setMenuOpen(false)}}><item.icon size={18}/><span>{item.label}</span>{item.id==='report'&&<span className="nav-plus">+</span>}</button>)}{profile&&['admin','verifier','moderator'].includes(profile.role)&&<><div className="side-label side-label-spaced">MANAGEMENT</div><button className={`nav-item ${tab==='admin'?'active':''}`} onClick={()=>setTab('admin')}><Shield size={18}/><span>Admin workspace</span></button></>}<div className="side-label side-label-spaced">HOW IT WORKS</div><button className={`nav-item ${tab==='howitworks'?'active':''}`} onClick={()=>{setTab('howitworks');setMenuOpen(false)}}><FileText size={18}/><span>Video Guides</span></button><button className={`nav-item ${tab==='completeguide'?'active':''}`} onClick={()=>{setTab('completeguide');setMenuOpen(false)}}><BookOpen size={18}/><span>Complete Guide</span></button><div className="sidebar-appearance"><span>INTERFACE STYLE</span><button type="button" className="appearance-toggle" onClick={toggleInterfaceStyle} aria-pressed={interfaceStyle==='glass'}><Layers size={16}/><span>{interfaceStyle==='glass'?'Liquid Glass enabled':'Switch to Liquid Glass'}</span><b>{interfaceStyle==='glass'?'ON':'OFF'}</b></button></div><div className="sidebar-bottom"><div className="sidebar-callout"><div className="callout-icon"><Heart size={17}/></div><b>Every community matters.</b><p>Help make local needs visible and actionable.</p><button onClick={openReport}>Report a need <ArrowUpRight size={14}/></button></div><div className="side-foot">FIXIT FOUNDATION · NIGERIA</div></div></aside>
 <main className="main-content"><div className="mobile-greeting"><span>FIXIT COMMUNITY</span><b>Let's make things better.</b></div>{!configured&&<div className="demo-banner"><span><Activity size={16}/> Preview mode</span><p>Sample data is displayed. Connect Supabase to enable accounts, reports, voting and live data.</p></div>}
 {tab==='home'&&<><button className="arena-bobble" onClick={()=>setTab('arena')}><Zap size={17}/><span><b>FixIt Arena</b><small>Daily challenge &amp; friend battles</small></span><ArrowUpRight size={17}/></button><section className="hero" data-tour-anchor="home"><div className="hero-copy"><span className="eyebrow">COMMUNITY-POWERED CHANGE</span><TypedHeadline/><p>Make the needs in your community visible. Bring neighbours together. Help turn shared concerns into real action.</p><div className="hero-actions"><button className="btn btn-light" onClick={openReport}><Plus size={17}/> Report a community need</button><button className="btn btn-ghost" onClick={()=>setTab('explore')}>Explore needs <ArrowUpRight size={16}/></button></div></div><div className="hero-art"><div className="hero-orbit orbit-one"/><div className="hero-orbit orbit-two"/><div className="hero-illustration"><MapPin size={48}/><span className="pin-dot">✓</span></div><div className="floating-note note-one"><Check size={14}/> Community verified</div><div className="floating-note note-two"><Heart size={14}/> Neighbours united</div></div><div className="hero-footer"><span><span className="mini-dot"/> COMMUNITY FIRST</span><span>36 STATES + FCT</span></div></section><DailyCivicRewards userId={profile?.id||null} onNavigate={setTab} flash={flash}/><section className="stats-grid"><Stat icon={<ClipboardList/>} label="Community needs" value={needs.length.toLocaleString()} detail="Visible reports"/><Stat icon={<BadgeCheck/>} label="Verified needs" value={needs.filter(n=>['verified','verified_qualified'].includes(n.status)).length.toLocaleString()} detail="Passed review"/><Stat icon={<HandHeart/>} label="Priority needs" value={needs.filter(n=>(n.priority_score||0)>=65).length.toLocaleString()} detail="Ready for attention"/><Stat icon={<MapPin/>} label="States & FCT" value="37" detail="National coverage"/></section><HomeNationalPolls onOpen={()=>setTab('voting')}/><SectionTitle title="Needs gaining attention" subtitle="Explore community reports and add your local voice." action="See all needs" onAction={()=>setTab('explore')}/><NeedList needs={filtered.slice(0,3)} onSelect={setSelected} onVote={castVote} onShare={shareReport} votes={votes} signedIn={!!profile} votesLoaded={votesLoaded}/><section className="bottom-cta"><div><span className="eyebrow">YOUR COMMUNITY. YOUR VOICE.</span><h2>Something needs fixing?</h2><p>Share what your community needs. Give others a chance to support it.</p></div><button className="btn btn-primary" onClick={openReport}>Make a report <ArrowUpRight size={16}/></button></section></>}
 {tab==='explore'&&<><PageHeading eyebrow="DISCOVER COMMUNITY NEEDS" title="Explore needs" subtitle="Find reports, see what your neighbours support and follow progress."/><div className="filter-bar" data-tour-anchor="explore"><div className="searchbox"><Search size={17}/><input placeholder="Search reports by title, issue, community, LGA or state" value={query} onChange={e=>setQuery(e.target.value)}/></div><select value={category} onChange={e=>setCategory(e.target.value)}><option>All categories</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select><select value={status} onChange={e=>setStatus(e.target.value)}><option>All statuses</option>{Object.keys(statusLabel).map(s=><option key={s} value={s}>{statusLabel[s]}</option>)}</select></div><div className="results-row"><span>{exploreDisplay.length} reports shown</span><span className="muted">{exploreGroups.eligible.length?"Available in your verified locality":exploreGroups.state.length?"No eligible local reports; showing reports from your state":exploreGroups.other.length?"No reports from your state; showing reports from elsewhere":"No reports available"}</span></div>{profile&&!profile.locality_verified&&<div className="form-note locality-verify-callout"><span>Your locality is not yet verified, so you cannot participate in reports. Complete locality verification to join activities in your area.</span><button className="btn btn-primary btn-small" onClick={()=>setTab('profile')}>Verify my locality</button></div>}{profile?.locality_verified&&!exploreGroups.eligible.length&&<div className="form-note"><span>{exploreGroups.state.length?`There are currently no reports you can participate in from your verified ward or LGA. Here are other reports from ${profile.state}.` : exploreGroups.other.length?`There are currently no available reports from your ward, LGA or ${profile.state}. You can explore reports from other states while waiting for local reports.`:`There are currently no available reports from your ward, LGA or ${profile.state}. Be the first to report a need in your community.`} <button className="btn btn-primary btn-small" onClick={openReport}>Report a community need</button></span></div>}<NeedList needs={exploreDisplay} onSelect={setSelected} onVote={castVote} onShare={shareReport} votes={votes} signedIn={!!profile} votesLoaded={votesLoaded}/></>}
 {tab==='report'&&<><PageHeading eyebrow="COMMUNITY REPORTING" title="Report a need" subtitle="Tell Nigeria what your community needs. A clear report helps others understand and support it." onShare={()=>void shareSection('report')}/><ReportForm profile={profile} onDone={()=>{setShowReport(false);setTab('explore');loadNeeds();flash('Your community need has been submitted.')}} onCancel={()=>setTab('home')} flash={flash} /></>}
 {tab==='impact'&&<ImpactTracker needs={needs} profile={profile} onExplore={()=>setTab('explore')} onShare={()=>void shareSection('impact')}/>}
 {tab==='voting'&&<VotingPanel profile={profile} flash={flash} getAttributedShareUrl={getAttributedShareUrl} recordShareTask={recordShareTask}/> }
 {tab==='leaderboard'&&<><PageHeading eyebrow="COMMUNITY RECOGNITION" title="National & state leaderboards" subtitle="See how verified members are contributing across FixIt."/><div className="arena-leaderboard-switch"><button className={leaderboardView==='civic'?'active':''} onClick={()=>setLeaderboardView('civic')}>Civic Leaderboards</button><button className={leaderboardView==='arena'?'active':''} onClick={()=>setLeaderboardView('arena')}>Arena Leaderboard</button></div>{leaderboardView==='civic'?<Leaderboards state={profile?.state||''} verified={!!profile?.locality_verified}/>:<FixItArena userId={profile?.id||null} state={profile?.state||''} verified={!!profile?.locality_verified} flash={flash} view="leaderboard" onNavigate={(next)=>{if(next==='leaderboard')setLeaderboardView('arena');setTab(next as Tab)}}/>}</>}
 {tab==='arena'&&<><PageHeading eyebrow="FIXIT KNOWLEDGE ARENA" title="FixIt Arena" subtitle="Daily knowledge challenges and live friend battles."/><FixItArena userId={profile?.id||null} state={profile?.state||''} verified={!!profile?.locality_verified} flash={flash} onNavigate={(next)=>setTab(next as Tab)}/></>}
 {tab==='about'&&<AboutPage profile={profile} flash={flash} onShare={()=>void shareSection('about')}/>}
 {tab==='howitworks'&&<HowItWorksPage userId={profile?.id||null} onShare={()=>void shareSection('howitworks')}/>}
 {tab==='completeguide'&&<CompleteGuidePage onShare={()=>void shareSection('completeguide')}/>}
 {tab==='privacy'&&<PolicyPage kind="privacy"/>}
 {tab==='cookies'&&<PolicyPage kind="cookies"/>}
 {tab==='terms'&&<TermsPage/>}
 {tab==='profile'&&<>
  <section className="profile-hero-banner"><div><span>FIXIT COMMUNITY</span><h1>My Profile</h1><p>Your account, rewards, streaks and impact on your community.</p></div><img src={`${import.meta.env.BASE_URL}assets/rewards/achievement-trophy.png`} alt="FixIt achievement trophy"/></section>
  <button className="arena-bobble" onClick={()=>setTab('arena')}><Zap size={17}/><span><b>FixIt Arena</b><small>Daily challenge &amp; friend battles</small></span><ArrowUpRight size={17}/></button>
  {profile?<div className="profile-dashboard profile-dashboard-v2">
   <section className="profile-identity-panel profile-identity-panel-v2">
    <div className="profile-identity-main">
     <div className={`profile-avatar ${profile.avatar_badge?'is-badge-avatar':''}`}>{profile.avatar_badge?<img src={`${import.meta.env.BASE_URL}assets/badges/${badgeAvatarFiles[profile.avatar_badge]}`} alt={`${profile.avatar_badge} badge avatar`}/>:profile.avatar_url?<img src={profile.avatar_url} alt="Profile photo"/>:initials(profile.display_name)}</div>
     <div className="profile-identity-copy"><h2>{profile.display_name}</h2><div className="profile-identity-badges"><span>{profile.role==='user'?'Concerned Citizen':profile.role==='govrep'?'Government Representative':profile.role==='volunteer'?'Volunteer':profile.role}</span><span className={`status-pill ${profile.locality_verified?'verified':'pending'}`}>{profile.locality_verified?<><img className="profile-verified-icon" src={`${import.meta.env.BASE_URL}assets/profile-ui/fixit-verified-badge.png`} alt=""/>{profile.locality_verification_level==='lga'?'LGA verified':'Community verified'}</>:'Locality not yet verified'}</span></div><p><MapPin size={14}/>{profile.community?`${profile.community}, `:''}{profile.lga}, {profile.state}</p>{profile.created_at&&<small className="profile-member-since">Member since {new Date(profile.created_at).toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'})}</small>}</div>
     <button className="profile-edit-icon" onClick={editProfile} aria-label="Edit profile"><Pencil size={17}/></button>
    </div>
    <ProfileRewardSummary/>
    <div className="profile-completeness"><div><b>Profile information</b><strong>{Math.min(100,Math.round(([profile.display_name,profile.state,profile.lga,profile.community,profile.avatar_url,profile.locality_verified?'verified':''].filter(Boolean).length/6)*100))}%</strong></div><div className="profile-progress"><span style={{width:`${Math.min(100,Math.round(([profile.display_name,profile.state,profile.lga,profile.community,profile.avatar_url,profile.locality_verified?'verified':''].filter(Boolean).length/6)*100))}%`}}/></div><button className="btn btn-outline btn-small" onClick={editProfile}><Pencil size={14}/> Edit profile</button></div>
    <div className="profile-photo-controls"><label className="btn btn-outline btn-small profile-photo-change">Change photo<input type="file" accept="image/jpeg,image/png,image/webp" onChange={e=>{const file=e.target.files?.[0];if(file)chooseProfilePhoto(file);e.currentTarget.value='';}}/></label>{profile.avatar_url&&<button className="btn btn-outline btn-small" onClick={()=>void removeProfilePhoto()} disabled={photoBusy}>Remove photo</button>}</div>
    <ProfileBadgeAvatarSelector userId={profile.id} selected={profile.avatar_badge||null} onSelected={badge=>setProfile(current=>current?{...current,avatar_badge:badge}:current)} flash={flash}/>
   </section>
   <details className="profile-accordion profile-accordion-streaks" open>
    <summary><span className="profile-accordion-icon streak-icon">🔥</span><b>Streaks</b><span className="profile-accordion-state">Open</span><ChevronDown size={19}/></summary>
    <div className="profile-accordion-body"><DailyCivicRewards userId={profile.id} onNavigate={setTab} flash={flash} showTasks={false}/></div>
   </details>
   <details className="profile-accordion profile-accordion-leaderboard">
    <summary><span className="profile-accordion-icon leaderboard-icon">🏆</span><b>Leaderboard</b><span className="profile-accordion-state">Collapsed</span><ChevronDown size={19}/></summary>
    <div className="profile-accordion-body"><Leaderboards state={profile.state||''} verified={!!profile.locality_verified}/></div>
   </details>
   <details className="profile-accordion profile-accordion-account">
    <summary><span className="profile-accordion-icon account-icon">👤</span><b>My Profile <small>(Account & Settings)</small></b><span className="profile-accordion-state">Collapsed</span><ChevronDown size={19}/></summary>
    <div className="profile-accordion-body">
     <CommunityProfile userId={profile.id} localityVerified={profile.locality_verified} flash={flash}/>
   <section className="profile-account-section"><div className="profile-account-heading"><div><span className="eyebrow">ACCOUNT & MEMBERSHIP</span><h3>Manage your FixIt account</h3></div><img className="profile-settings-art" src={`${import.meta.env.BASE_URL}assets/profile-ui/settings-icon.png`} alt=""/></div>
    <div className="profile-account-grid">
     <div className="profile-account-card"><h4>Personal information</h4><div className="profile-account-row"><span>Gender</span><b>{profile.gender?(profile.gender==='prefer_not_to_say'?'Prefer not to say':profile.gender==='male'?'Male':'Female'):'Not provided'}</b><button className="btn btn-outline btn-small" onClick={editGender}>Update</button></div><div className="profile-account-row"><span>Date of birth <small>Private</small></span><b>{profile.date_of_birth||'Not provided'}</b><button className="btn btn-outline btn-small" onClick={editDateOfBirth}>Update</button></div><div className="profile-account-row"><span>Account role</span><b>{profile.role==='user'?'Concerned Citizen':profile.role==='govrep'?'Government Representative':profile.role==='volunteer'?'Volunteer':profile.role}</b></div><div className="profile-account-row"><span>Voting eligibility</span><b>{!profile.locality_verified?'Not yet eligible':profile.locality_verification_level==='lga'?'LGA and wider polls':'Verified community polls'}</b></div></div>
     <div className="profile-account-card"><h4>Locality verification</h4><p>{profile.locality_verified?'Your locality has been verified.':'Verify your residence to participate in location-based voting and community activities.'}</p>{!profile.locality_verified&&<button className="btn btn-primary btn-small" onClick={requestLocality} disabled={localityBusy}>{localityBusy?'Submitting…':'Request locality verification'}</button>}</div>
     <PushNotificationSettings userId={profile.id} verified={profile.locality_verified}/><div className="profile-account-card"><h4>Membership programmes</h4>{profile.locality_verified&&(profile.role==='user'||profile.role==='volunteer')&&<>{profile.role==='user'&&<GovRepApplyPanel profile={profile} flash={flash}/>}<VolunteerApplyPanel profile={profile} flash={flash}/></>}</div>
     <div className="profile-account-card"><h4>Security & rewards</h4><label className="auto-signout-setting">
 <span className="auto-signout-copy">
  <strong>Sign out when I close FixIt</strong>
  <small>End your session when you close FixIt. You will need to sign in again when you return.</small>
 </span>
 <input
  type="checkbox"
  checked={autoSignOutOnClose}
  onChange={event=>{
   const enabled=event.currentTarget.checked;
   localStorage.setItem('fixit-auto-signout-on-close',enabled?'true':'false');
   setAutoSignOutOnClose(enabled);
  }}
  aria-label="Sign out when I close FixIt"
 />
</label>
<MfaSecuritySettings flash={flash} isAdmin={profile.role==='admin'}/><WithdrawalPinSetup flash={flash}/><button className="btn btn-outline btn-small" onClick={editProfile}>Edit personal information</button><button className="btn btn-outline btn-small" onClick={signOut}><LogOut size={14}/> Sign out</button><button className="btn btn-outline btn-small danger-outline" onClick={deleteAccount}>Delete my account</button></div>
    </div>
   </section>
    </div>
   </details>
   <CommunityBadgeCollection userId={profile.id} localityVerified={profile.locality_verified} flash={flash}/>
   <CommunityTokenCard localityVerified={profile.locality_verified}/>
  </div>:<div className="impact-empty"><div className="impact-icon"><Users size={28}/></div><h3>Join your community on FixIt</h3><p>Create an account to report needs, vote on local reports and follow progress.</p><button className="btn btn-primary" onClick={()=>setAuthOpen(true)}>Create account / Sign in</button></div>}
 </>}
 {tab==='admin'&&<AdminPanel profile={profile} needs={needs} flash={flash} refresh={loadNeeds}/>}
 </main></div><footer className="footer"><div className="footer-brandline"><span>© {new Date().getFullYear()} FixIt Foundation</span><b>9ja is home, let's FixIt.</b></div><nav className="footer-links" aria-label="Footer navigation"><button className="footer-donate" onClick={()=>setDonateOpen(true)}>Donate <Heart size={13}/></button><button className="footer-tour" onClick={startTour}>Take a tour</button><button onClick={()=>setTab('about')}>About FixIt</button><button onClick={()=>setTab('privacy')}>Privacy</button><button onClick={()=>setTab('cookies')}>Cookies</button><button onClick={()=>setTab('terms')}>Terms</button><a href="https://wa.me/2348021211159" target="_blank" rel="noreferrer">WhatsApp contact</a><a className="footer-social-link" href="https://www.facebook.com/fixit9ja.org" target="_blank" rel="noopener noreferrer" aria-label="FixIt on Facebook" title="Facebook: @fixit9ja.org"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M13.4 21v-8h2.7l.4-3.1h-3.1V8c0-.9.3-1.5 1.6-1.5h1.7V3.7c-.3 0-1.3-.1-2.5-.1-2.5 0-4.2 1.5-4.2 4.3v2.4H7.2v3.1H10v8h3.4z"/></svg><span>@fixit9ja.org</span></a><a className="footer-social-link footer-social-x" href="https://x.com/letsfixit9ja" target="_blank" rel="noopener noreferrer" aria-label="FixIt on X" title="X: @letsfixit9ja"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M18.9 2H22l-6.8 7.8L23.2 22h-6.3L12 14.6 5.6 22H2.4l7.3-8.4L1.8 2h6.5l4.5 6.8L18.9 2zm-1.1 17.8h1.7L7.3 4.1H5.5l12.3 15.7z"/></svg><span>@letsfixit9ja</span></a><button type="button" className="footer-theme-toggle" onClick={toggleColorTheme} aria-label={colorTheme==='light'?'Switch to dark theme':'Switch to light theme'} aria-pressed={colorTheme==='dark'}>{colorTheme==='light'?<Moon size={14}/>:<Sun size={14}/>}<span>{colorTheme==='light'?'Night theme':'Light theme'}</span></button></nav><div className="footer-powered"><span>Built for communities across Nigeria.</span></div></footer>{!cookieChoice&&<div className="cookie-banner"><div><b>Privacy and cookies</b><p>FixIt uses essential browser storage to keep your session and remember this notice. We do not use advertising cookies.</p></div><div><button className="btn btn-outline btn-small" onClick={()=>setTab('cookies')}>Cookie details</button><button className="btn btn-primary btn-small" onClick={()=>{localStorage.setItem('fixit-cookie-choice','essential-only');setCookieChoice('essential-only')}}>Continue</button></div></div>}
 {!tourPromptDismissed&&!tourOpen&&!tourPickerOpen&&!authOpen&&<div className="tour-prompt" role="region" aria-label="Optional FixIt tour"><span>Take a tour?</span><button type="button" onClick={()=>showGuide(({home:"welcome",explore:"participation",report:"report",impact:"welcome",voting:"voting",profile:"profile",admin:"profile",about:"welcome",howitworks:"welcome",completeguide:"welcome",privacy:"welcome",cookies:"welcome",terms:"welcome"} as Record<Tab,string>)[tab]||"welcome")}>Take a tour</button><button type="button" className="tour-prompt-close" aria-label="Dismiss tour suggestion" onClick={()=>{localStorage.setItem('fixit-tour-prompt-dismissed','1');setTourPromptDismissed(true)}}><X size={14}/></button></div>}
 {tourPickerOpen&&<div className="tour-backdrop" role="presentation"><section className="tour-card tour-picker" role="dialog" aria-modal="true" aria-labelledby="tour-picker-title"><div className="tour-topline"><span>FIXIT LEARNING CENTRE</span><button className="tour-skip" onClick={()=>setTourPickerOpen(false)}>Close <X size={14}/></button></div><h2 id="tour-picker-title">Take a Tour</h2><p>Choose a guide. You can follow the steps now, skip them and return to the feature later, or reopen any guide whenever you need it.</p><div className="tour-picker-list">{tourGuides.map(g=><button key={g.id} className="tour-picker-item" onClick={()=>showGuide(g.id)}><span><b>{g.title}</b><small>{g.steps.length} guided steps</small></span><ChevronRight size={17}/></button>)}</div></section></div>}
 {tourOpen&&<div className="tour-backdrop" role="presentation">{tourRect&&<div className="tour-spotlight" style={{top:tourRect.top-7,left:tourRect.left-7,width:tourRect.width+14,height:tourRect.height+14}}/>}<section className="tour-card" role="dialog" aria-modal="true" aria-labelledby="tour-title"><div className="tour-topline"><span>FIXIT GUIDE · {activeGuide.title.toUpperCase()}</span><div className="tour-skip-actions"><button className="tour-skip" onClick={()=>{localStorage.setItem(`fixit-tour-never-${tourId}`,'1');closeTour()}}>Never show this guide again</button><button className="tour-skip" onClick={closeTour}>Skip <X size={14}/></button></div></div><div className="tour-progress"><span style={{width:`${((tourStep+1)/activeGuide.steps.length)*100}%`}}/></div><div className="tour-step-count">STEP {tourStep+1} OF {activeGuide.steps.length}</div><h2 id="tour-title">{activeGuide.steps[tourStep].title}</h2><p>{activeGuide.steps[tourStep].body}</p><div className="tour-actions"><button className="btn btn-outline" onClick={()=>{closeTour();setTab(activeGuide.steps[tourStep].tab)}}>Open this section</button><div>{tourStep>0&&<button className="btn btn-outline" onClick={()=>advanceTour(-1)}>Back</button>} <button className="btn btn-primary" onClick={()=>advanceTour(1)}>{tourStep===activeGuide.steps.length-1?'Finish':'Next'} <ChevronRight size={16}/></button></div></div><button className="tour-all-guides" onClick={()=>{setTourOpen(false);setTourPickerOpen(true)}}>Browse all guides</button></section></div>}
 {notice&&<div className="toast"><span>{notice}</span>{pendingShareTask&&<button type="button" className="toast-retry" onClick={()=>void retryShareTask()} disabled={shareTaskRetryBusy}>{shareTaskRetryBusy?'Retrying…':'Retry'}</button>}<button onClick={()=>setNotice('')} aria-label="Dismiss notification"><X size={15}/></button></div>}
 {donateOpen&&<div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)setDonateOpen(false)}}><section className="modal donate-modal" role="dialog" aria-modal="true" aria-label="Support FixIt 9ja"><button className="modal-close" onClick={()=>setDonateOpen(false)}><X/></button><span className="eyebrow">SUPPORT COMMUNITY ACTION</span><h2>Donate to FixIt 9ja</h2><p>Your contribution can help make genuine community needs visible and support practical interventions.</p>{donationLoadError?<div className="form-note">Donation information is temporarily unavailable.</div>:donationRows.length?<div className="donation-wallet-list">{donationRows.map((wallet:any)=><div className="donation-wallet" key={wallet.id}><div><b>{wallet.title}</b><small>{wallet.method_type==='crypto'?`${wallet.coin_name} · ${wallet.network}`:wallet.method_type==='bank'?`${wallet.bank_name} · ${wallet.account_name}`:'Donation information'}</small></div><code>{wallet.wallet_address||wallet.account_number||wallet.instructions}</code>{wallet.instructions&&<small>{wallet.instructions}</small>}<button className="btn btn-outline btn-small" onClick={()=>{const value=wallet.wallet_address||(wallet.method_type==='bank'?`Bank: ${wallet.bank_name}\nAccount name: ${wallet.account_name}\nAccount number: ${wallet.account_number}`:wallet.instructions);if(value)void navigator.clipboard.writeText(value).then(()=>flash(`${wallet.title} copied.`)).catch(()=>flash('Could not copy donation information.'))}}>Copy {wallet.method_type==='bank'?'account details':wallet.method_type==='crypto'?'address':'details'}</button></div>)}</div>:<div className="donation-wallet-empty"><Heart size={22}/><b>Donation details will appear here when published.</b><small>Please use only donation details displayed on this official FixIt 9ja website.</small></div>}<button className="btn btn-primary" onClick={()=>setDonateOpen(false)}>Close</button></section></div>}{photoUrl&&<div className="modal-backdrop photo-editor-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)closePhotoEditor();}}><section className="modal photo-editor" role="dialog" aria-modal="true" aria-label="Adjust profile photo"><button className="modal-close" onClick={closePhotoEditor}><X/></button><h2>Adjust profile photo</h2><p>Move and zoom the image until the circular preview shows exactly what you want.</p><div className="photo-crop-window"><img src={photoUrl} alt="Profile photo crop preview" style={(()=>{const w=photoSize?.width||1,h=photoSize?.height||1,side=Math.min(w,h),crop=side/photoZoom,cx=w/2+photoX*(w-crop)/2,cy=h/2+photoY*(h-crop)/2,scale=220/crop;return {position:"absolute" as const,width:w*scale,height:h*scale,maxWidth:"none",left:110-cx*scale,top:110-cy*scale};})()} /></div><label>Zoom <input type="range" min="1" max="3" step="0.01" value={photoZoom} onChange={e=>setPhotoZoom(Number(e.target.value))}/></label><label>Horizontal position <input type="range" min="-1" max="1" step="0.01" value={photoX} onChange={e=>setPhotoX(Number(e.target.value))}/></label><label>Vertical position <input type="range" min="-1" max="1" step="0.01" value={photoY} onChange={e=>setPhotoY(Number(e.target.value))}/></label><div className="form-actions"><button className="btn btn-outline" onClick={closePhotoEditor} disabled={photoBusy}>Cancel</button><button className="btn btn-primary" onClick={()=>void saveProfilePhoto()} disabled={photoBusy}>{photoBusy?'Saving…':'Save photo'}</button></div></section></div>}
 {profileEditWarningOpen&&profile&&<div className="modal-backdrop" onMouseDown={()=>setProfileEditWarningOpen(false)}><section className="modal profile-edit-warning" role="dialog" aria-modal="true" aria-labelledby="profile-edit-warning-title" onMouseDown={e=>e.stopPropagation()}><h2 id="profile-edit-warning-title">Important: before editing your profile</h2><p>You can edit your personal information only once every 180 days (approximately six months). Saving an edit will remove your current locality verification, and you will need to request verification again. You will not be able to edit your profile again until the 180-day period has passed.</p><p>Please ensure your new information is accurate before proceeding.</p><div className="form-actions"><button className="btn btn-outline" onClick={()=>setProfileEditWarningOpen(false)}>Cancel</button><button className="btn btn-primary" onClick={()=>{setProfileEditWarningOpen(false);setProfileEditOpen(true)}}>Continue to edit</button></div></section></div>}{profileEditOpen&&profile&&<ProfileEditModal profile={profile} required={profileSetupRequired} onClose={()=>{if(!profileSetupRequired)setProfileEditOpen(false)}} onSaved={()=>{setProfileEditOpen(false);setProfileSetupRequired(false);void loadProfile(profile.id);flash('Profile update processed. If your information changed, your previous locality verification has been cleared. Please request verification again.')}} flash={flash}/>}
 {authOpen&&<AuthModal onClose={()=>setAuthOpen(false)} onNotice={flash} initialMode={passwordRecovery?'recovery':authMode}/>}<FixAssistant userId={profile?.id||null}/><MfaChallengeGate flash={flash} isAdmin={profile?.role==='admin'}/>
 {challengeTarget&&<div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget&&!challengeBusy)setChallengeTarget(null)}}><section className="modal civic-action-modal" role="dialog" aria-modal="true" aria-labelledby="challenge-modal-title"><button className="modal-close" onClick={()=>setChallengeTarget(null)} disabled={challengeBusy}><X/></button><span className="eyebrow">REPORT CHALLENGE</span><h2 id="challenge-modal-title">Why are you challenging this report?</h2><p>Give a specific, factual reason. Challenges must be between 30 and 150 characters. Do not include private personal information.</p><label htmlFor="challenge-reason">Your reason</label><textarea id="challenge-reason" rows={4} minLength={30} maxLength={150} value={challengeReason} onChange={e=>setChallengeReason(e.target.value)} placeholder="Explain what is inaccurate, duplicated or already resolved…"/><small>{challengeReason.trim().length}/150 characters (minimum 30)</small><div className="form-actions"><button className="btn btn-outline" onClick={()=>setChallengeTarget(null)} disabled={challengeBusy}>Cancel</button><button className="btn btn-primary" onClick={()=>void submitChallenge()} disabled={challengeBusy||challengeReason.trim().length<30||challengeReason.trim().length>150}>{challengeBusy?'Submitting…':'Submit challenge'}</button></div></section></div>}
 {manualLocalityOpen&&<div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget&&!localityBusy)setManualLocalityOpen(false)}}><section className="modal civic-action-modal" role="dialog" aria-modal="true" aria-labelledby="manual-locality-title"><button className="modal-close" onClick={()=>setManualLocalityOpen(false)} disabled={localityBusy}><X/></button><span className="eyebrow">LOCALITY VERIFICATION</span><h2 id="manual-locality-title">Add a short residence explanation</h2><p>Automatic verification could not confirm your locality. Briefly explain how you live in this community. Be truthful and do not enter identity numbers or other sensitive information.</p><label htmlFor="manual-locality-evidence">Your explanation</label><textarea className="manual-locality-evidence" id="manual-locality-evidence" rows={4} maxLength={1000} value={manualLocalityEvidence} onChange={e=>setManualLocalityEvidence(e.target.value)} placeholder="I live in this locality and have my residence here…"/><small>{manualLocalityEvidence.trim().length}/1,000 characters (minimum 10)</small><div className="form-actions"><button className="btn btn-outline" onClick={()=>setManualLocalityOpen(false)} disabled={localityBusy}>Cancel</button><button className="btn btn-primary" onClick={()=>void submitManualLocalityEvidence()} disabled={localityBusy||manualLocalityEvidence.trim().length<10}>{localityBusy?'Submitting…':'Submit for review'}</button></div></section></div>}
 {selected&&<NeedModal need={selected} profile={profile} vote={castVote} votes={votes} close={()=>setSelected(null)}/> }
 </div>
}
function Stat({icon,label,value,detail}:{icon:ReactNode;label:string;value:string;detail:string}){return <div className="stat-card"><div className="stat-icon">{icon}</div><div><span>{label}</span><b>{value}</b><small>{detail}</small></div></div>}
function PageHeading({eyebrow,title,subtitle,onShare}:{eyebrow:string;title:string;subtitle:string;onShare?:()=>void}){return <div className="page-heading"><span className="eyebrow">{eyebrow}</span><h1>{title}</h1><p>{subtitle}</p>{onShare&&<div className="section-share-row"><button type="button" className="btn btn-outline btn-small section-share-button" onClick={onShare}><Share2 size={14}/> Share section</button></div>}</div>}
function SectionTitle({title,subtitle,action,onAction}:{title:string;subtitle:string;action:string;onAction:()=>void}){return <div className="section-title"><div><h2>{title}</h2><p>{subtitle}</p></div><button onClick={onAction}>{action} <ChevronRight size={15}/></button></div>}
function NeedList({needs,onSelect,onVote,onShare,votes,signedIn,votesLoaded}:{needs:Need[];onSelect:(n:Need)=>void;onVote:(n:Need,t:VoteType)=>void;onShare:(n:Need)=>void;votes:Record<string,VoteType>;signedIn:boolean;votesLoaded:boolean}){if(!needs.length)return <div className="empty-state"><div className="empty-icon"><Search size={25}/></div><h3>No matching reports</h3><p>Try changing your search or filters.</p></div>;return <div className="need-list">{needs.map(n=><article className="need-card" key={n.id}><div className="need-card-top"><span className="category-tag">{n.category}</span><PublicBadge userId={n.reporter_id}/><span className={`status-pill ${n.status==='verified'||n.status==='verified_qualified'?'verified':n.status==='rejected'?'rejected':'pending'}`}>{statusLabel[n.status]||n.status}</span></div><button className="need-title" onClick={()=>onSelect(n)}>{n.title}</button>{n.evidence?.length?(()=>{const imageUrl=supabase?.storage.from('need-evidence').getPublicUrl(n.evidence[0]).data.publicUrl;return imageUrl?<button className="need-card-image" onClick={()=>onSelect(n)} aria-label={`View evidence for ${n.title}`}><img src={imageUrl} alt={`First photo for ${n.title}`} loading="lazy"/></button>:null})():null}<p className="need-description">{n.description.length>260?<><span>{n.description.slice(0,260).trimEnd()}…</span> <button type="button" className="need-read-more" onClick={()=>onSelect(n)}>Read more</button></>:n.description}</p><div className="need-meta"><span><MapPin size={14}/>{n.community ? `${n.community} · ` : ''}{n.locality_scope==='state'?'State-wide':n.locality_scope==='lga'?'LGA-wide':'Community-wide'} · {n.lga}, {n.state}</span><span><Users size={14}/>{n.people_affected.toLocaleString()} affected (est.)</span><span>{new Date(n.created_at).toLocaleDateString('en-GB',{day:'2-digit',month:'2-digit',year:'numeric'})}</span></div><div className="need-card-bottom"><div className="vote-counts"><span className="support-count"><ThumbsUp size={15}/>{n.weighted_support_count??n.support_count??0} {n.report_mode==='outside_verified_locality'?'weighted support':'support'}</span><span className="challenge-count"><ThumbsDown size={15}/>{n.challenge_count||0} challenge</span></div>{signedIn&&<p className="vote-final-note">{votes[n.id]?`Your ${votes[n.id]} vote is final and cannot be changed.`:'One vote per report. Your support or challenge cannot be changed.'}</p>}<div className="vote-actions"><button disabled={signedIn&&(!votesLoaded||!!votes[n.id])} title="One final vote per report" className={votes[n.id]==='support'?'voted':''} onClick={()=>onVote(n,'support')}><ThumbsUp size={15}/> Support</button><button disabled={signedIn&&(!votesLoaded||!!votes[n.id])} title="One final vote per report" className={votes[n.id]==='challenge'?'voted challenge-voted':''} onClick={()=>onVote(n,'challenge')}><ThumbsDown size={15}/> Challenge</button><button className="view-btn" onClick={()=>onSelect(n)}>Details <ChevronRight size={15}/></button>
  <button className="view-btn" onClick={()=>void onShare(n)}>Share</button></div></div></article>)}</div>}

type VotingPoll = {id:string;share_token?:string|null;title:string;description:string;poll_type:string;geographic_scope:'national'|'state'|'lga'|'community';state:string|null;lga:string|null;community:string|null;starts_at:string;ends_at:string;status:'draft'|'published'|'cancelled'};
type VotingCandidate = {id:string;poll_id:string;candidate_name:string;party_name:string|null;party_logo_url?:string|null;ballot_number:number};
const NIGERIAN_PARTIES=[
  ['A','Accord','/party-logos/a.jpg'],['AA','Action Alliance','/party-logos/aa.jpg'],['AAC','African Action Congress','/party-logos/aac.jpeg'],['ADC','African Democratic Congress','/party-logos/adc.png'],['ADP','Action Democratic Party','/party-logos/adp.jpg'],['APC','All Progressives Congress','/party-logos/apc.png'],['APGA','All Progressives Grand Alliance','/party-logos/apga.jpg'],['APM','Allied Peoples Movement','/party-logos/apm.jpg'],['APP','Action Peoples Party','/party-logos/app.jpg'],['BP','Boot Party','/party-logos/bp.jpeg'],['DLA','Democratic Leadership Alliance','/party-logos/dla.jpg'],['LP','Labour Party','/party-logos/lp.jpeg'],['NDC','Nigeria Democratic Congress','/party-logos/ndc.jpg'],['NDP','National Democratic Party','/party-logos/ndp.jpg'],['NNPP','New Nigeria Peoples Party','/party-logos/nnpp.jpg'],['NRM','National Rescue Movement','/party-logos/nrm.jpg'],['PDP','Peoples Democratic Party','/party-logos/pdp.png'],['PRP','Peoples Redemption Party','/party-logos/prp.png'],['SDP','Social Democratic Party','/party-logos/sdp.jpg'],['YPP','Young Progressives Party','/party-logos/ypp.jpeg'],['YP','Youth Party','/party-logos/yp.jpeg'],['ZLP','Zenith Labour Party','/party-logos/zlp.png']
] as const;
type CandidateDraft={name:string;party:string;logo:string};
function pollOrderKey(userId:string,pollId:string,candidateId:string){const value=`${userId}:${pollId}:${candidateId}`;let hash=2166136261;for(let i=0;i<value.length;i++){hash^=value.charCodeAt(i);hash=Math.imul(hash,16777619)}return hash>>>0;}

function VotingPanel({profile,flash,getAttributedShareUrl,recordShareTask}:{profile:Profile|null;flash:(s:string)=>void;getAttributedShareUrl:(kind:'report'|'poll',token:string)=>Promise<string>;recordShareTask:(taskKey:'share_report'|'share_poll',sourceId:string)=>Promise<void>}) {
  const [polls,setPolls]=useState<VotingPoll[]>([]);
  const [candidates,setCandidates]=useState<VotingCandidate[]>([]);const [ballotOrder,setBallotOrder]=useState<Record<string,VotingCandidate[]>>({});
  const [voted,setVoted]=useState<Record<string,boolean>>({});
  const [results,setResults]=useState<Record<string,any>>({});
  const [busy,setBusy]=useState('');
  const [voteConfirm,setVoteConfirm]=useState<{poll:VotingPoll;candidate:VotingCandidate}|null>(null);
  const [title,setTitle]=useState('');
  const [description,setDescription]=useState('');
  const [pollType,setPollType]=useState<'election'|'community_issue'>('community_issue');
  const [electionLevel,setElectionLevel]=useState('presidential');
  const [scope,setScope]=useState<'national'|'state'|'lga'|'community'>('national');
  const [state,setState]=useState(profile?.state||'');
  const [lga,setLga]=useState(profile?.lga||'');
  const [community,setCommunity]=useState(profile?.community||'');
  const [startsAt,setStartsAt]=useState('');
  const [endsAt,setEndsAt]=useState('');
  const [options,setOptions]=useState('');
  const [candidateDrafts,setCandidateDrafts]=useState<CandidateDraft[]>([{name:'',party:'',logo:''},{name:'',party:'',logo:''}]);
  const [pollQuery,setPollQuery]=useState(()=>new URLSearchParams(window.location.search).get('poll')||'');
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
      if(choiceError)flash(choiceError.message);else {setCandidates((choices||[]) as VotingCandidate[]);if(profile?.locality_verified){const orders:Record<string,VotingCandidate[]>={};for(const p of rows.filter(x=>x.status==='published')){const {data}=await supabase.rpc('get_poll_ballot',{p_poll_id:p.id});if(data?.candidates)orders[p.id]=data.candidates as VotingCandidate[];}setBallotOrder(orders);}}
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
  // Load results immediately for returning voters, then refresh live aggregates every eight seconds.
  useEffect(()=>{
    if(!supabase||!profile)return;
    const refresh=()=>polls.filter(p=>voted[p.id]&&p.status==='published').forEach(p=>{void supabase!.rpc('get_poll_results',{p_poll_id:p.id}).then(({data,error})=>{if(!error&&data)setResults(v=>({...v,[p.id]:data}));});});
    refresh();
    const timer=window.setInterval(refresh,8000);
    return()=>window.clearInterval(timer);
  },[polls,voted,profile?.id]);

  function matches(p:VotingPoll){
    if(!profile?.locality_verified)return false;
    const level=profile.locality_verification_level||'community';
    if(p.geographic_scope==='national')return true;
    if(norm(profile.state)!==norm(p.state))return false;
    if(p.geographic_scope==='state')return true;
    if(norm(profile.lga)!==norm(p.lga))return false;
    if(p.geographic_scope==='lga')return true;
    return level==='community'&&norm(profile.community)===norm(p.community);
  }
  async function sharePoll(p:VotingPoll){
    if(!p.share_token){flash('This poll does not yet have a share link. Please refresh the page and try again.');return;}
    let shareUrl:string;
    try{shareUrl=await getAttributedShareUrl('poll',p.share_token)}catch(error){flash(error instanceof Error?error.message:'Your referral link could not be prepared.');return;}
    let shared=false;
    try{
      if(navigator.share){await navigator.share({title:p.title,text:`View this FixIt 9ja civic poll: ${p.title}`,url:shareUrl});shared=true;}
      else{await navigator.clipboard.writeText(shareUrl);flash('Poll link copied with your referral code.');shared=true;}
    }catch(error){
      if(error instanceof Error&&error.name==='AbortError')return;
      try{await navigator.clipboard.writeText(shareUrl);flash('Poll link copied with your referral code.');shared=true;}
      catch{flash('Unable to share or copy this poll link.');}
    }
    if(shared)await recordShareTask('share_poll',p.id);
  }
  async function createPoll(e:FormEvent){
    e.preventDefault();
    if(!supabase||!profile||!isAdmin)return;
    const entries=pollType==='election'
      ? candidateDrafts.filter(x=>x.name.trim()).map((x,i)=>({candidate_name:x.name.trim(),party_name:x.party.trim()||null,party_logo_url:x.logo.trim()||null,ballot_number:i+1}))
      : options.split('\n').map(x=>x.trim()).filter(Boolean).map((line,i)=>({candidate_name:line,party_name:null,party_logo_url:null,ballot_number:i+1}));
    if(entries.length<2){flash('Add at least two candidates or voting options, one per line.');return;}
    if(entries.some(x=>x.candidate_name.length<2)){flash('Each candidate or option needs a name of at least two characters.');return;}
    if(!startsAt||!endsAt||new Date(endsAt)<=new Date(startsAt)){flash('Choose a valid voting start and end time.');return;}
    if(scope!=='national'&&!state.trim()){flash('Select a state for this poll.');return;}
    if((scope==='lga'||scope==='community')&&!lga.trim()){flash('Enter the LGA for this poll.');return;}
    if(scope==='community'&&!community.trim()){flash('Enter the community for this poll.');return;}
    if(pollType==='election'&&((electionLevel==='presidential'&&scope!=='national')||(electionLevel==='governorship'&&scope!=='state')||(electionLevel==='lga_chairmanship'&&scope!=='lga'))){flash('The geographic scope does not match the selected election type.');return;}
    setBusy('create');
    const {data:poll,error}=await supabase.from('voting_polls').insert({
      title:title.trim(),description:description.trim(),poll_type:pollType, election_level:pollType==='election'?electionLevel:null,
      geographic_scope:scope,
      state:scope==='national'?null:state.trim(),
      lga:scope==='national'||scope==='state'?null:lga.trim(),
      community:scope!=='community'?null:community.trim(),
      starts_at:new Date(startsAt).toISOString(),ends_at:new Date(endsAt).toISOString(),status:'draft',created_by:profile.id
    }).select('*').single();
    if(error||!poll){flash(error?.message||'Could not create poll.');setBusy('');return;}
    const {error:choiceError}=await supabase.from('voting_candidates').insert(entries.map(x=>({...x,poll_id:poll.id})));
    if(choiceError){await supabase.from('voting_polls').delete().eq('id',poll.id);flash('Poll options could not be saved: '+choiceError.message);setBusy('');return;}
    setTitle('');setDescription('');setOptions('');setCandidateDrafts([{name:'',party:'',logo:''},{name:'',party:'',logo:''}]);setStartsAt('');setEndsAt('');
    flash('Poll created as a draft. Review it, then publish when ready.');
    await load();setBusy('');
  }
  async function setPollStatus(p:VotingPoll,status:'published'|'cancelled'){
    if(!supabase||!isAdmin)return;
    setBusy(p.id);
    const {error}=await supabase.from('voting_polls').update({status,updated_at:new Date().toISOString()}).eq('id',p.id);
    if(error)flash(error.message);else{flash(status==='published'?'Poll published.':'Poll cancelled.');if(status==='published'){const {error:pushError}=await supabase.functions.invoke('push-campaign',{body:{type:'poll',poll_id:p.id}});if(pushError)flash('Poll published, but push notification could not be sent: '+pushError.message)}await load();}
    setBusy('');
  }
  async function deletePoll(p:VotingPoll){
    if(!supabase||!isAdmin)return;
    if(!await fixitConfirm('Permanently delete this voting process, all options and every ballot already cast? This cannot be undone.'))return;
    const reason=await fixitPrompt('Add an optional reason. This will be recorded with the deletion.', '', {title:'Delete voting process',label:'Reason (optional)',multiline:true})||null;
    setBusy('delete-'+p.id);
    const {data,error}=await supabase.rpc('delete_voting_poll_admin',{p_poll_id:p.id,p_reason:reason});
    if(error)flash(error.message);else{setPolls(rows=>rows.filter(x=>x.id!==p.id));setCandidates(rows=>rows.filter(x=>x.poll_id!==p.id));setResults(v=>{const n={...v};delete n[p.id];return n});setVoted(v=>{const n={...v};delete n[p.id];return n});flash(data?.message||'Voting process deleted.');}
    setBusy('');
  }
  async function cast(p:VotingPoll,c:VotingCandidate){
    if(!profile){flash('Sign in and verify your locality before voting.');return;}
    if(!matches(p)){flash('Your verified locality does not match this poll’s geographic scope.');return;}
    if(voted[p.id]){flash('You have already voted in this poll.');return;}
    setVoteConfirm({poll:p,candidate:c});
  }
  async function confirmPollVote(){
    if(!voteConfirm||!supabase||busy)return;
    const {poll,candidate}=voteConfirm;
    setBusy(poll.id);
    const {data,error}=await supabase.rpc('cast_poll_vote',{p_poll_id:poll.id,p_candidate_id:candidate.id});
    if(error)flash(error.message);else{setVoted(v=>({...v,[poll.id]:true}));flash(data?.message||'Vote recorded.');window.dispatchEvent(new Event('fixit-rewards-refresh'));const [{data:ballot},{data:aggregate}]=await Promise.all([supabase.rpc('get_poll_ballot',{p_poll_id:poll.id}),supabase.rpc('get_poll_results',{p_poll_id:poll.id})]);if(ballot?.candidates)setBallotOrder(v=>({...v,[poll.id]:ballot.candidates as VotingCandidate[]}));if(aggregate)setResults(v=>({...v,[poll.id]:aggregate}));}
    setBusy('');setVoteConfirm(null);
  }
  async function showResults(p:VotingPoll){
    if(!supabase)return;
    setBusy('results-'+p.id);
    const {data,error}=await supabase.rpc('get_poll_results',{p_poll_id:p.id});
    if(error)flash(error.message);else setResults(v=>({...v,[p.id]:data}));
    setBusy('');
  }
  const now=Date.now();
  return <section className="voting-panel" data-tour-anchor="voting">
    <PageHeading eyebrow="PUBLIC VOICE & DEMOCRATIC RESEARCH" title="Voting" subtitle="Participate in national mock elections and geographically scoped public-issue polls. Your ballot is private; published research uses aggregated results."/>
    {!profile&&<div className="form-note"><Shield size={18}/><span>Only signed-in users with verified localities can cast votes. You can browse published polls without signing in.</span></div>}
    {profile&&!profile.locality_verified&&<div className="form-note"><Shield size={18}/><span>Your locality must be verified before you can participate in any poll.</span></div>}
    {isAdmin&&<form className="report-form voting-admin-form" onSubmit={createPoll}>
      <h3>Create a voting poll</h3>
      <label>Poll title<input required minLength={5} maxLength={140} value={title} onChange={e=>setTitle(e.target.value)} placeholder="e.g. Presidential Mock Election 2027"/></label>
      <label>Description<textarea rows={3} maxLength={3000} value={description} onChange={e=>setDescription(e.target.value)} placeholder="Explain the purpose and neutral voting instructions."/></label>
      <div className="form-grid"><label>Poll type<select value={pollType} onChange={e=>{const v=e.target.value as 'election'|'community_issue';setPollType(v);if(v==='election')setScope(electionLevel==='presidential'?'national':scope)}}><option value="community_issue">Public issue poll</option><option value="election">Mock election</option></select></label>{pollType==='election'&&<label>Election type<select value={electionLevel} onChange={e=>{const v=e.target.value;setElectionLevel(v);setScope(v==='presidential'?'national':v==='governorship'?'state':v==='lga_chairmanship'?'lga':scope==='national'?'state':scope)}}><option value="presidential">Presidential</option><option value="governorship">Governorship</option><option value="senatorial">Senatorial</option><option value="house_of_representatives">House of Representatives</option><option value="state_assembly">State Assembly</option><option value="lga_chairmanship">LGA Chairmanship</option><option value="other">Other election</option></select></label>}<label>Geographic scope<select disabled={pollType==='election'&&electionLevel==='presidential'} value={scope} onChange={e=>setScope(e.target.value as typeof scope)}><option value="national">National</option><option value="state">State</option><option value="lga">LGA</option><option value="community">Community</option></select></label></div>
      {pollType==='election'&&<div className="form-note"><Shield size={16}/><span>Configure the geographic scope to match the election. Presidential elections are normally national; governorship elections are state-wide, while LGA elections are LGA-wide.</span></div>}
      {scope!=='national'&&<div className="form-grid"><label>State<select required value={state} onChange={e=>{setState(e.target.value);setLga('');setCommunity('')}}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label>{(scope==='lga'||scope==='community')&&<GeoLgaInput state={state} value={lga} onChange={setLga} required/>}{scope==='community'&&<GeoWardInput state={state} lga={lga} value={community} onChange={setCommunity} required/>}</div>}
      <div className="form-grid fixit-date-grid"><div className="fixit-date-form-field"><span>Voting opens</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose when voting should open.',startsAt,{title:'Voting opens',label:'Opening date and time',inputType:'datetime-local',required:true});if(value!==null)setStartsAt(value)}}>{startsAt?new Date(startsAt).toLocaleString():'Choose date and time'}</button></div><div className="fixit-date-form-field"><span>Voting closes</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose when voting should close.',endsAt,{title:'Voting closes',label:'Closing date and time',inputType:'datetime-local',required:true,min:startsAt||undefined});if(value!==null)setEndsAt(value)}}>{endsAt?new Date(endsAt).toLocaleString():'Choose date and time'}</button></div></div>
      {pollType==='election'?<div className="candidate-builder"><datalist id="fixit-party-directory">{NIGERIAN_PARTIES.flatMap(([acronym,name])=>[<option key={acronym} value={name} label={acronym}/>,<option key={`${acronym}-code`} value={acronym}/>])}</datalist><div className="candidate-builder-head"><b>Election candidates</b><small className="muted">Search the INEC party directory by name or acronym, then add the candidate and logo.</small></div>{candidateDrafts.map((candidate,index)=><div className="candidate-editor" key={index}><div className="candidate-editor-title"><b>Candidate {index+1}</b>{candidateDrafts.length>2&&<button type="button" className="candidate-remove" onClick={()=>setCandidateDrafts(rows=>rows.filter((_,i)=>i!==index))}>Remove</button>}</div><label>Candidate name<input required value={candidate.name} onChange={e=>setCandidateDrafts(rows=>rows.map((r,i)=>i===index?{...r,name:e.target.value}:r))} placeholder="Full candidate name"/></label><label>Political party<input list="fixit-party-directory" value={candidate.party} onChange={e=>{const raw=e.target.value;const match=NIGERIAN_PARTIES.find(([acronym,name])=>acronym.toLowerCase()===raw.trim().toLowerCase()||name.toLowerCase()===raw.trim().toLowerCase());setCandidateDrafts(rows=>rows.map((r,i)=>i===index?{...r,party:match?match[1]:raw,logo:match?match[2]:r.logo}:r))}} placeholder="Search party name or acronym"/></label><label>Party logo image URL<input type="url" value={candidate.logo} onChange={e=>setCandidateDrafts(rows=>rows.map((r,i)=>i===index?{...r,logo:e.target.value}:r))} placeholder="https://…/party-logo.png"/></label>{candidate.logo&&<div className="candidate-logo-preview"><img src={candidate.logo} alt="Party logo preview" onError={e=>{e.currentTarget.style.display='none'}}/><small>Logo preview</small></div>}</div>)}<button type="button" className="btn btn-outline" onClick={()=>setCandidateDrafts(rows=>[...rows,{name:'',party:'',logo:''}])}>+ Add another candidate</button><small className="muted">Choose a party to attach its supplied logo automatically. You can replace the logo URL if needed. Logos appear in square, rounded boxes on ballots and results.</small></div>:<><label>Voting options<textarea required rows={5} value={options} onChange={e=>setOptions(e.target.value)} placeholder={'One option per line: Yes\nNo\nUndecided'}/></label><small className="muted">Each line becomes one ballot choice.</small></>}
      <small className="muted">Polls are saved as drafts and must be published by an administrator.</small>
      <button className="btn btn-primary" disabled={busy==='create'}>{busy==='create'?'Creating…':'Create draft poll'}</button>
    </form>}
    <div className="voting-list"><h3>Available polls</h3><div className="searchbox"><Search size={17}/><input aria-label="Search voting exercises" placeholder="Search voting exercises by title, subject or location" value={pollQuery} onChange={e=>setPollQuery(e.target.value)}/></div>
      {polls.filter(p=>(p.status==='published'||isAdmin)&&(`${p.title} ${p.description} ${p.state||''} ${p.lga||''} ${p.community||''}`).toLowerCase().includes(pollQuery.toLowerCase())||(p.status==='published'||isAdmin)&&(p.id===pollQuery||p.share_token===pollQuery)).map(p=>{
        const rawChoices=ballotOrder[p.id]||candidates.filter(c=>c.poll_id===p.id);const choices=[...rawChoices].sort((a,b)=>pollOrderKey(profile?.id||'guest',p.id,a.id)-pollOrderKey(profile?.id||'guest',p.id,b.id));
        const active=p.status==='published'&&now>=new Date(p.starts_at).getTime()&&now<new Date(p.ends_at).getTime();
        const ended=now>=new Date(p.ends_at).getTime();
        const scopeText=p.geographic_scope==='national'?'National':p.geographic_scope==='state'?p.state||'State':p.geographic_scope==='lga'?`${p.lga}, ${p.state}`:`${p.community}, ${p.lga}, ${p.state}`;
        return <article className="voting-card" key={p.id}>
          <div className="voting-card-top"><span className="category-tag">{(p.poll_type==='election'||p.poll_type==='presidential_election')?`${(p as any).election_level||'Presidential'} mock election`:'Public issue poll'}</span><span className={`status-pill ${active?'verified':'pending'}`}>{p.status==='draft'?'Draft':p.status==='cancelled'?'Cancelled':active?'Voting open':ended?'Voting closed':'Scheduled'}</span></div>
          <h3>{p.title}</h3><p>{p.description}</p><div className="voting-card-share"><button className="btn btn-outline btn-small" onClick={()=>void sharePoll(p)}>Share poll</button></div><div className="voting-meta"><span>{scopeText}</span><span>Opens {new Date(p.starts_at).toLocaleDateString('en-GB',{day:'2-digit',month:'2-digit',year:'numeric'})}</span><span>Closes {new Date(p.ends_at).toLocaleDateString('en-GB',{day:'2-digit',month:'2-digit',year:'numeric'})}</span></div>
          {p.status==='published'&&!voted[p.id]&&<div className="voting-choices">{choices.map(c=><div className="voting-choice" key={c.id}>{c.party_logo_url&&<img className="party-logo" src={c.party_logo_url} alt={`${c.party_name||c.candidate_name} logo`} loading="lazy"/>}<div><b>{c.candidate_name}</b>{c.party_name&&<small>{c.party_name}</small>}</div><button className="btn btn-outline" disabled={!active||!profile?.locality_verified||!matches(p)||voted[p.id]||busy===p.id} onClick={()=>void cast(p,c)}>{voted[p.id]?'Vote recorded':'Vote'}</button></div>)}</div>}
          {profile?.locality_verified&&p.status==='published'&&!matches(p)&&<small className="muted">This poll is outside your verified geographic area.</small>}
          {p.status==='published'&&voted[p.id]&&<div className="vote-recorded-note"><Shield size={15}/> Your vote has been recorded. You are seeing the live results for this poll.</div>}{p.status==='published'&&((voted[p.id]&&profile?.locality_verified)||isAdmin)&&<div className="voting-results"><button className="btn btn-outline" disabled={busy==='results-'+p.id||(!results[p.id]&&!isAdmin)} onClick={()=>void showResults(p)}>{busy==='results-'+p.id?'Refreshing…':'Refresh live results'}</button>{results[p.id]&&<div><b>{Number(results[p.id].total_votes||0).toLocaleString()} total {Number(results[p.id].total_votes||0)===1?'vote':'votes'}</b><small className="muted">This is a civic participation poll, not an official election. Gender and geographic groups with fewer than five ballots are hidden for privacy.</small>{Number(results[p.id].total_votes||0)<20&&<small className="muted">Percentages are hidden until at least 20 votes have been cast.</small>}{[...(results[p.id].candidates||[])].sort((a:any,b:any)=>Number(b.votes||0)-Number(a.votes||0)||String(a.candidate_name).localeCompare(String(b.candidate_name))).map((r:any)=>{const pct=Number(results[p.id].total_votes)?Number(r.votes||0)/Number(results[p.id].total_votes)*100:0;return <div className="voting-result-row" key={r.candidate_id}><div className="voting-result-head">{r.party_logo_url&&<img className="party-logo" src={r.party_logo_url} alt=""/>}<b>{r.candidate_name}</b><span>{Number(r.votes||0).toLocaleString()} {Number(r.votes||0)===1?'vote':'votes'}{Number(results[p.id].total_votes||0)>=20?` · ${pct.toFixed(1)}%`:''}</span></div>{Number(results[p.id].total_votes||0)>=20&&<div className="voting-bar"><span style={{width:`${pct}%`}}/></div>}<small>Gender: {Object.entries(r.gender||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'Hidden for privacy'}</small><small>State distribution: {Object.entries(r.states||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'Hidden for privacy'}</small><small>LGA distribution: {Object.entries(r.lgas||{}).map(([k,v])=>`${k}: ${v}`).join(' · ')||'Hidden for privacy'}</small></div>})}</div>}</div>}
          {isAdmin&&<div className="form-actions">{p.status==='draft'&&<button className="btn btn-primary" disabled={busy===p.id||choices.length<2} onClick={()=>void setPollStatus(p,'published')}>Publish poll</button>}{p.status!=='cancelled'&&<button className="btn btn-outline" disabled={busy===p.id} onClick={()=>void setPollStatus(p,'cancelled')}>Cancel poll</button>}<button className="btn btn-outline" disabled={busy==='delete-'+p.id||busy===p.id} onClick={()=>void deletePoll(p)}>{busy==='delete-'+p.id?'Deleting…':'Delete voting process'}</button></div>}
        </article>;
      })}
      {!polls.some(p=>p.status==='published'||isAdmin)&&<div className="impact-empty"><Vote size={28}/><h3>No polls are available yet.</h3><p>When FixIt administrators publish a mock election or public-issue poll, it will appear here.</p></div>}
    </div>
    {voteConfirm&&<div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget&&!busy)setVoteConfirm(null)}}><section className="modal civic-action-modal" role="dialog" aria-modal="true" aria-labelledby="poll-vote-confirm-title"><button className="modal-close" onClick={()=>setVoteConfirm(null)} disabled={!!busy}><X/></button><span className="eyebrow">CONFIRM YOUR BALLOT</span><h2 id="poll-vote-confirm-title">Confirm your selection</h2><p>You selected <b>{voteConfirm.candidate.candidate_name}</b> for “{voteConfirm.poll.title}”. Each eligible member may vote only once in this poll. Your ballot cannot be changed after submission.</p><div className="form-actions"><button className="btn btn-outline" onClick={()=>setVoteConfirm(null)} disabled={!!busy}>Go back</button><button className="btn btn-primary" onClick={()=>void confirmPollVote()} disabled={!!busy}>{busy?'Submitting ballot…':'Confirm and vote'}</button></div></section></div>}
  </section>;
}


function HomeNationalPolls({onOpen}:{onOpen:()=>void}){
 const [rows,setRows]=useState<any[]>([]);
 useEffect(()=>{let live=true;if(!supabase)return;supabase.from('voting_polls').select('id,title,description,poll_type,starts_at,ends_at').eq('status','published').eq('geographic_scope','national').order('ends_at',{ascending:true}).then(({data})=>{if(live)setRows((data||[]).filter(p=>Date.now()>=new Date(p.starts_at).getTime()&&Date.now()<new Date(p.ends_at).getTime()))});return()=>{live=false}},[]);
 if(!rows.length)return null;
 return <section className="home-polls"><div className="section-title"><div><h2>National conversations</h2><p>Ongoing civic voting across Nigeria.</p></div><button onClick={onOpen}>All polls <ChevronRight size={15}/></button></div><div className="home-poll-grid">{rows.slice(0,3).map(p=><article className="home-poll-card" key={p.id}><span className="category-tag">{(p.poll_type==='election'||p.poll_type==='presidential_election')?`${p.election_level||'Presidential'} mock election`:'National civic poll'}</span><h3>{p.title}</h3><p>{p.description}</p><small>Closes {new Date(p.ends_at).toLocaleString()}</small><button className="btn btn-primary btn-small" onClick={onOpen}>Participate <ArrowUpRight size={14}/></button></article>)}</div></section>
}

function VolunteerApplyPanel({profile,flash}:{profile:Profile;flash:(s:string)=>void}){
 const [application,setApplication]=useState<any>(null),[quota,setQuota]=useState(0),[motivation,setMotivation]=useState(''),[busy,setBusy]=useState(false);
 async function load(){if(!supabase)return;const [{data:app,error},{count}]=await Promise.all([
  supabase.from('volunteer_applications').select('id,status,review_note,created_at').eq('user_id',profile.id).eq('state',profile.state).eq('lga',profile.lga).maybeSingle(),
  supabase.from('volunteer_applications').select('id',{count:'exact',head:true}).eq('state',profile.state).eq('lga',profile.lga).eq('status','approved')
 ]);if(!error)setApplication(app);setQuota(count||0)}
 useEffect(()=>{void load()},[profile.id,profile.state,profile.lga]);
 async function submit(e:FormEvent){e.preventDefault();if(!supabase||busy)return;setBusy(true);const {data,error}=await supabase.rpc('submit_volunteer_application',{p_motivation:motivation});setBusy(false);if(error){flash(error.message);return}flash(data?.message||'Application submitted.');setMotivation('');await load()}
 if(profile.role==='volunteer')return <section className="volunteer-panel"><span className="status-pill verified">Approved volunteer</span><h3>Thank you for serving your LGA.</h3><p>Your volunteer role is active in {profile.lga}, {profile.state}.</p><button className="btn btn-outline" onClick={async()=>{if(!supabase||!await fixitConfirm('Leave your volunteer role? This will release your LGA position. You cannot reapply for the same LGA.'))return;const {data,error}=await supabase.rpc('leave_volunteer_role');if(error)flash(error.message);else{flash(data?.message||'Volunteer role ended.');window.location.reload()}}}>Leave volunteer role</button></section>;
 if(application)return <section className="volunteer-panel"><span className={`status-pill ${application.status==='approved'?'verified':application.status==='rejected'?'rejected':'pending'}`}>{application.status}</span><h3>Volunteer application</h3><p>{application.status==='pending'?'Your application is awaiting administrator review.':application.status==='rejected'?'Your application was rejected. A second application for this LGA is not permitted.':application.review_note||'Your previous application is closed.'}</p></section>;
 if(quota>=5)return <section className="volunteer-panel"><h3>Become a volunteer</h3><p>The five volunteer positions for {profile.lga}, {profile.state} are currently filled.</p></section>;
 return <section className="volunteer-panel"><span className="eyebrow">SERVE YOUR COMMUNITY</span><h3>Become a volunteer</h3><p>Apply to support responsible community participation in {profile.lga}. There are {5-quota} of 5 volunteer positions currently available.</p><form className="report-form" onSubmit={submit}><label>Why would you like to volunteer for your LGA?<textarea required minLength={30} maxLength={1500} rows={4} value={motivation} onChange={e=>setMotivation(e.target.value)} placeholder="Tell us how you would support community reporting and participation."/></label><button className="btn btn-primary" disabled={busy||motivation.trim().length<30}>{busy?'Submitting…':'Become a volunteer'}</button><small className="muted">One application per LGA. Rejected applications cannot be resubmitted. Maximum five approved volunteers per LGA.</small></form></section>
}

function VolunteerAdminQueue({profile,flash}:{profile:Profile|null;flash:(s:string)=>void}){
 const [rows,setRows]=useState<any[]>([]),[busy,setBusy]=useState('');
 async function load(){if(!supabase||profile?.role!=='admin')return;const {data,error}=await supabase.from('volunteer_applications').select('id,user_id,state,lga,motivation,status,created_at').in('status',['pending','approved']).order('created_at',{ascending:true});if(error){flash('Volunteer queue: '+error.message);return}const ids=[...new Set((data||[]).map((r:any)=>r.user_id))];const {data:people}=ids.length?await supabase.from('profiles').select('id,display_name').in('id',ids):{data:[] as any[]};const byId=new Map((people||[]).map((x:any)=>[x.id,x.display_name]));setRows((data||[]).map((r:any)=>({...r,applicant_name:byId.get(r.user_id)||'FixIt member'})))}
 useEffect(()=>{void load()},[profile?.id]);
 async function decide(id:string,decision:'approved'|'rejected'|'revoked'){if(!supabase||profile?.role!=='admin')return;const note=await fixitPrompt(decision==='rejected'?'Add an optional reason for rejecting this application.':'Add an optional approval note.', '', {title:decision==='rejected'?'Rejection reason':'Approval note',label:'Note (optional)',multiline:true})||null;setBusy(id);const {data,error}=await supabase.rpc('review_volunteer_application',{p_application_id:id,p_decision:decision,p_note:note});setBusy('');if(error){flash(error.message);return}flash(data?.message||'Volunteer application updated.');await load()}
 if(profile?.role!=='admin')return null;
 return <section className="admin-list"><h3>Volunteer applications ({rows.length})</h3>{rows.map(r=><div className="admin-row" key={r.id}><div><b>{r.applicant_name||'FixIt member'}</b><small>{r.lga}, {r.state} · {r.status} · {new Date(r.created_at).toLocaleDateString()}</small><p className="volunteer-motivation">{r.motivation}</p></div><div className="admin-actions">{r.status==='pending'?<><button disabled={busy===r.id} onClick={()=>void decide(r.id,'approved')}>Approve</button><button disabled={busy===r.id} onClick={()=>void decide(r.id,'rejected')}>Reject</button></>:<button disabled={busy===r.id} onClick={()=>void decide(r.id,'revoked')}>Revoke volunteer</button>}</div></div>)}{!rows.length&&<p className="muted">No pending applications or active volunteers.</p>}</section>
}

function ImpactTracker({needs,profile,onExplore,onShare}:{needs:Need[];profile:Profile|null;onExplore:()=>void;onShare:()=>void}) {
 const [projects,setProjects]=useState<any[]>([]),[updates,setUpdates]=useState<Record<string,any[]>>({}),[busy,setBusy]=useState(false),[reportMilestones,setReportMilestones]=useState<any[]>([]),[reportUpdates,setReportUpdates]=useState<Record<string,any[]>>({});
 const [adminReady,setAdminReady]=useState(false);const [title,setTitle]=useState(''),[summary,setSummary]=useState(''),[state,setState]=useState(''),[lga,setLga]=useState(''),[community,setCommunity]=useState(''),[category,setCategory]=useState('Community development'),[status,setStatus]=useState('proposed'),[budget,setBudget]=useState(''),[raised,setRaised]=useState(''),[partner,setPartner]=useState(''),[target,setTarget]=useState(''),[linkedNeed,setLinkedNeed]=useState(''),[evidenceUrls,setEvidenceUrls]=useState('');
 const admin=profile?.role==='admin'&&adminReady;
 async function load(){if(!supabase)return;const {data,error}=await supabase.from('fixit_impact_projects').select('*').order('created_at',{ascending:false});if(error){if(!/does not exist|schema cache/i.test(error.message))console.error(error);setProjects([]);return;}setProjects(data||[]);if(data?.length){const {data:history}=await supabase.from('fixit_impact_updates').select('*').in('project_id',data.map((x:any)=>x.id)).order('created_at',{ascending:false});const grouped:Record<string,any[]>={};(history||[]).forEach((u:any)=>(grouped[u.project_id]??=[]).push(u));setUpdates(grouped)}const {data:milestones}=await supabase.from('need_milestones').select('*').order('created_at',{ascending:false}).limit(200);setReportMilestones(milestones||[]);if(milestones?.length){const {data:history}=await supabase.from('need_milestone_updates').select('*').in('milestone_id',milestones.map((m:any)=>m.id)).order('created_at',{ascending:false});const grouped:Record<string,any[]>={};(history||[]).forEach((u:any)=>(grouped[u.milestone_id]??=[]).push(u));setReportUpdates(grouped)}}
 useEffect(()=>{void load();},[]);useEffect(()=>{if(profile?.role==='admin'&&supabase)supabase.auth.mfa.getAuthenticatorAssuranceLevel().then(({data})=>setAdminReady(data?.currentLevel==='aal2'));else setAdminReady(false)},[profile?.id,profile?.role]);
 async function create(e:FormEvent){e.preventDefault();if(!supabase)return;setBusy(true);const {error}=await supabase.from('fixit_impact_projects').insert({title,summary,state,lga:lga||null,community:community||null,category,status,budget_amount:budget?Number(budget):null,amount_raised:raised?Number(raised):0,public_partner:partner||null,target_date:target||null,linked_need_id:linkedNeed||null,created_by:profile?.id,updated_by:profile?.id,evidence_urls:evidenceUrls.split(/\r?\n/).map(x=>x.trim()).filter(x=>/^https?:\/\//i.test(x)).slice(0,10)});setBusy(false);if(error){void fixitAlert(error.message);return;}setTitle('');setSummary('');setBudget('');setRaised('');setPartner('');setTarget('');setLinkedNeed('');setEvidenceUrls('');await load();}
 async function addUpdate(projectId:string){if(!supabase)return;const text=await fixitPrompt('Enter a public progress update. Use at least five characters.', '', {title:'Add progress update',label:'Progress update',multiline:true,required:true});if(!text||text.trim().length<5)return;const {error}=await supabase.from('fixit_impact_updates').insert({project_id:projectId,update_text:text.trim(),created_by:profile?.id});if(error)void fixitAlert(error.message);else await load()}
 async function editProject(p:any){if(!supabase||!admin)return;const nextStatus=await fixitPrompt('Enter one of: proposed, assessing, approved, fundraising, funded, in_progress, completed, paused, cancelled.',p.status,{title:'Update project status',label:'Project status',required:true});if(!nextStatus)return;const allowed=['proposed','assessing','approved','fundraising','funded','in_progress','completed','paused','cancelled'];if(!allowed.includes(nextStatus)){void fixitAlert('Invalid project status.');return;}const budgetValue=await fixitPrompt('Enter the published budget in NGN, or leave blank to keep the current value.',p.budget_amount==null?'':String(p.budget_amount),{title:'Published budget',label:'Amount (NGN)',inputType:'number',min:'0',step:'0.01'});const raisedValue=await fixitPrompt('Enter funds raised in NGN, or leave blank to keep the current value.',String(p.amount_raised||0),{title:'Funds raised',label:'Amount (NGN)',inputType:'number',min:'0',step:'0.01'});const partnerValue=await fixitPrompt('Enter the public partner, or leave blank to keep the current value.',p.public_partner||'',{title:'Public partner',label:'Partner name'});const {error}=await supabase.from('fixit_impact_projects').update({status:nextStatus,budget_amount:budgetValue===''?p.budget_amount:Number(budgetValue),amount_raised:raisedValue===''?p.amount_raised:Number(raisedValue),public_partner:partnerValue||p.public_partner,updated_at:new Date().toISOString(),updated_by:profile?.id}).eq('id',p.id);if(error)void fixitAlert(error.message);else await load()}
 const statusText=(s:string)=>({proposed:'Proposed',assessing:'Under assessment',approved:'Approved',fundraising:'Fundraising',funded:'Funded',in_progress:'In progress',completed:'Completed',paused:'Paused',cancelled:'Cancelled'} as Record<string,string>)[s]||s;
 return <section className="impact-tracker" data-tour-anchor="impact"><PageHeading eyebrow="TRANSPARENCY & ACCOUNTABILITY" title="Impact tracker" subtitle="Follow documented community interventions, their milestones, funding information and published outcomes." onShare={onShare}/><div className="impact-summary-grid"><div><b>{projects.length}</b><span>Published projects</span></div><div><b>{projects.filter(p=>p.status==='in_progress').length}</b><span>In progress</span></div><div><b>{projects.filter(p=>p.status==='completed').length}</b><span>Completed</span></div><div><b>{needs.filter(n=>['verified','verified_qualified'].includes(n.status)).length}</b><span>Verified community needs</span></div></div>{reportMilestones.map(m=>{const n=needs.find(x=>x.id===m.need_id);return <article className="impact-project report-impact-project" key={`report-${m.id}`}><div className="impact-project-head"><span className="category-tag">Community report milestone</span><span className={`status-pill ${m.status==='completed'?'verified':'pending'}`}>{String(m.status||'planned').replace('_',' ')}</span></div><h3>{m.title}</h3><p>{m.description}</p><div className="impact-project-meta"><span><MapPin size={13}/>{n?[n.community,n.lga,n.state].filter(Boolean).join(', '):'Community report'}</span>{m.target_date&&<span>Target: {new Date(m.target_date).toLocaleDateString()}</span>}{m.completed_at&&<span>Completed: {new Date(m.completed_at).toLocaleDateString()}</span>}</div>{n&&<small>Related need: {n.title}</small>}{(reportUpdates[m.id]||[]).map(u=><div className="impact-update" key={u.id}><small>{new Date(u.created_at).toLocaleString()}</small><p>{u.update_text}</p></div>)}</article>})}{projects.map(p=><article className="impact-project" key={p.id}><div className="impact-project-head"><span className="category-tag">{p.category}</span><span className={`status-pill ${p.status==='completed'?'verified':'pending'}`}>{statusText(p.status)}</span></div><h3>{p.title}</h3><p>{p.summary}</p><div className="impact-project-meta"><span><MapPin size={13}/>{[p.community,p.lga,p.state].filter(Boolean).join(', ')}</span>{p.public_partner&&<span>Partner: {p.public_partner}</span>}{p.target_date&&<span>Target: {new Date(p.target_date).toLocaleDateString()}</span>}</div>{p.budget_amount!=null&&<div className="impact-finance"><div><span>Published budget</span><b>{p.currency} {Number(p.budget_amount).toLocaleString()}</b></div><div><span>Reported funds raised</span><b>{p.currency} {Number(p.amount_raised||0).toLocaleString()}</b></div></div>}{p.linked_need_id&&<small>Linked community report: {needs.find(n=>n.id===p.linked_need_id)?.title||'View related report in Explore'}</small>}{(updates[p.id]||[]).map(u=><div className="impact-update" key={u.id}><small>{new Date(u.created_at).toLocaleString()}</small><p>{u.update_text}</p></div>)}{p.evidence_urls?.length>0&&<div className="impact-evidence">{p.evidence_urls.map((url:string,i:number)=><a key={url} href={url} target="_blank" rel="noreferrer">Evidence {i+1}</a>)}</div>}{admin&&<div className="impact-admin-actions"><button className="btn btn-outline btn-small" onClick={()=>void editProject(p)}>Edit status / finance</button><button className="btn btn-outline btn-small" onClick={()=>void addUpdate(p.id)}>Add progress update</button><button className="btn btn-outline btn-small" onClick={async()=>{if(!supabase||!await fixitConfirm('Delete this impact project and its updates?'))return;const {error}=await supabase.from('fixit_impact_projects').delete().eq('id',p.id);if(error)void fixitAlert(error.message);else await load()}}>Delete project</button></div>}</article>)}{admin&&<form className="report-form impact-admin-form" onSubmit={create}><h3>Publish an impact project</h3><p className="muted">Only publish information that FixIt is authorised to disclose. Use accurate financial figures and dated evidence.</p><label>Project title<input required minLength={5} maxLength={160} value={title} onChange={e=>setTitle(e.target.value)}/></label><label>Project summary<textarea required minLength={10} maxLength={3000} rows={4} value={summary} onChange={e=>setSummary(e.target.value)}/></label><div className="form-grid"><label>State<select required value={state} onChange={e=>setState(e.target.value)}><option value="">Select state</option>{STATES.map(x=><option key={x[0]} value={x[1]}>{x[1]}</option>)}</select></label><label>Category<input value={category} onChange={e=>setCategory(e.target.value)} required/></label></div><div className="form-grid"><label>LGA (optional)<input value={lga} onChange={e=>setLga(e.target.value)}/></label><label>Community (optional)<input value={community} onChange={e=>setCommunity(e.target.value)}/></label></div><div className="form-grid"><label>Project status<select value={status} onChange={e=>setStatus(e.target.value)}>{['proposed','assessing','approved','fundraising','funded','in_progress','completed','paused','cancelled'].map(x=><option key={x} value={x}>{x.replace('_',' ')}</option>)}</select></label><div className="fixit-date-form-field"><span>Target date</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose the project target date.',target,{title:'Project target date',label:'Target date',inputType:'date'});if(value!==null)setTarget(value)}}>{target?new Date(`${target}T12:00:00`).toLocaleDateString():'Choose date'}</button></div></div><div className="form-grid"><label>Budget (NGN)<input type="number" min="0" step="0.01" value={budget} onChange={e=>setBudget(e.target.value)}/></label><label>Funds raised (NGN)<input type="number" min="0" step="0.01" value={raised} onChange={e=>setRaised(e.target.value)}/></label></div><label>Public partner (optional)<input value={partner} onChange={e=>setPartner(e.target.value)}/></label><label>Evidence URLs (one per line)<textarea rows={3} value={evidenceUrls} onChange={e=>setEvidenceUrls(e.target.value)} placeholder="https://…"/></label><label>Link to a community report (optional)<select value={linkedNeed} onChange={e=>setLinkedNeed(e.target.value)}><option value="">No linked report</option>{needs.map(n=><option key={n.id} value={n.id}>{n.title} — {n.lga}, {n.state}</option>)}</select></label><button className="btn btn-primary" disabled={busy}>{busy?'Publishing…':'Publish impact project'}</button></form>}{!projects.length&&<div className="impact-empty"><div className="impact-icon"><HandHeart size={30}/></div><h3>Community needs deserve visible progress.</h3><p>There are no public intervention projects published yet. Verified reports remain discoverable in the community needs directory.</p><button className="btn btn-primary" onClick={onExplore}>Explore community needs</button></div>}<section className="impact-method-note"><Shield size={19}/><div><b>How to read this tracker</b><p>Project status, budgets, funds raised, partners and progress updates are published as supplied and reviewed by authorised FixIt administrators. A verified report is not automatically a funded project. Figures are not independently audited unless expressly stated.</p></div></section></section>;
}

function AboutPage({profile,flash,onShare}:{profile:Profile|null;flash:(s:string)=>void;onShare:()=>void}) {
  const [title,setTitle]=useState('About FixIt 9ja');
  const [body,setBody]=useState('FixIt 9ja connects communities with the needs that matter most.');
  const [busy,setBusy]=useState(false);
  const [editing,setEditing]=useState(false);
  useEffect(()=>{if(!supabase)return;supabase.from('site_content').select('title,body').eq('content_key','about').maybeSingle().then(({data,error})=>{if(error)flash(error.message);else if(data){setTitle(data.title);setBody(data.body);}})},[]);
  async function save(){if(!supabase||profile?.role!=='admin'){flash('Administrator access required.');return;}setBusy(true);const {error}=await supabase.from('site_content').upsert({content_key:'about',title,body,published:true,updated_by:profile.id,updated_at:new Date().toISOString()},{onConflict:'content_key'});setBusy(false);flash(error?error.message:'About page updated successfully.');if(!error)setEditing(false);}
  const sections=useMemo(()=>{const lines=body.split(/\r?\n/);const groups:{heading:string;content:string[]}[]=[];let current={heading:'Introduction',content:[] as string[]};const topLevel=/^(PART\s+(?:ONE|TWO|THREE|FOUR|FIVE|SIX|SEVEN|EIGHT|[A-Z0-9]+)\s*[:—-].*|BE PART OF THE CHANGE|OUR COMMITMENT)$/i;for(const line of lines){const t=line.trim();if(topLevel.test(t)){if(current.content.length||current.heading)groups.push(current);current={heading:t.replace(/:$/,''),content:[]};}else current.content.push(line);}if(current.content.length||!groups.length)groups.push(current);return groups.filter(g=>g.heading||g.content.some(x=>x.trim()));},[body]);
  return <section className="about-page"><PageHeading eyebrow="WHO WE ARE" title={title} subtitle="9ja is home, let's FixIt. Every community matters. Every voice counts." onShare={onShare}/><div className="about-intro"><p>FixIt 9ja is an independent Nigerian community development, civic participation and democratic research platform. Explore how it works, the tools available to citizens and the initiatives being developed.</p><div className="about-brand-note"><span>COMMUNITY REPORTING</span><span>CIVIC VOTING</span><span>DEVELOPMENT ACCOUNTABILITY</span><span>POINTS & REFERRALS</span></div></div><div className="about-accordion">{sections.map((section,i)=><details className="about-section" key={`${section.heading}-${i}`} open={i===0}><summary><span className="about-section-number">{String(i+1).padStart(2,'0')}</span><strong>{section.heading||`About FixIt section ${i+1}`}</strong><ChevronDown size={18}/></summary><div className="about-section-content">{section.content.map((line,j)=>{const t=line.trim();if(!t||t==='---')return <div className="about-line-space" key={j}/>;const markdownHeading=t.match(/^#{2,4}\s+(.+)$/);if(markdownHeading)return <h4 className="about-subheading" key={j}>{markdownHeading[1]}</h4>;if(/^[-•]\s/.test(t))return <p className="about-bullet" key={j}>{t.replace(/^[-•]\s/,'')}</p>;if(/^\d+(?:\.\d+)*[.)]?\s+/.test(t))return <h4 className="about-subheading" key={j}>{t}</h4>;const bold=t.match(/^\*\*(.+?)\*\*\s*(.*)$/);if(bold)return <p key={j}><b>{bold[1]}</b> {bold[2]}</p>;return <p key={j}>{t.replace(/\*\*(.*?)\*\*/g,'$1')}</p>})}</div></details>)}</div>{profile?.role==='admin'&&<section className="about-admin-editor"><div className="about-admin-head"><div><span className="eyebrow">CONTENT MANAGEMENT</span><h3>Admin-editable About page</h3></div><button className="btn btn-outline btn-small" onClick={()=>setEditing(v=>!v)}>{editing?'Close editor':'Edit content'}</button></div>{editing&&<div className="report-form"><label>Page title<input value={title} onChange={e=>setTitle(e.target.value)}/></label><label>Complete page content<textarea rows={22} value={body} onChange={e=>setBody(e.target.value)}/></label><small className="muted">Use PART ONE:, PART TWO:, PART THREE:, PART FOUR: and PART FIVE: on separate lines. Each Part becomes one collapsible section; numbered subheadings and all text remain inside that Part.</small><button className="btn btn-primary" disabled={busy} onClick={save}>{busy?'Saving…':'Save About page'}</button></div>}</section>}</section>;
}

function TermsPage() {
 return <section className="policy-page">
  <PageHeading eyebrow="FIXIT 9JA · PLATFORM RULES" title="Terms of Service" subtitle="The terms that apply when you access or use FixIt 9ja."/>
  <p><b>Effective date:</b> 28 December 2026</p>
  <p>These Terms of Service (“Terms”) govern your access to and use of FixIt 9ja (“FixIt”, “we”, “us” or “our”), including its website, community reporting tools, civic voting features and related services. By creating an account, signing in or using the platform, you agree to these Terms. If you do not agree, do not use FixIt.</p>
  <h2>1. About FixIt 9ja</h2>
  <p>FixIt 9ja is a community participation platform designed to help people identify needs in their communities, assess reports, participate in civic research and follow public responses to community priorities. FixIt may facilitate visibility, community assessment, referrals, partnerships or direct interventions. A report, vote or referral does not guarantee that a project will be funded, approved or completed.</p>
  <h2>2. Eligibility and accounts</h2>
  <ul><li>You must be at least 18 years old to create and operate an account.</li><li>You must provide information that is accurate and keep your sign-in credentials secure.</li><li>One person must not create or operate multiple accounts to manipulate reports, votes, points or other platform activity.</li><li>You are responsible for activity carried out through your account. Notify us promptly if you believe it has been accessed without permission.</li><li>We may request additional information or verification where reasonably necessary to protect the platform and its users.</li></ul>
  <h2>3. Locality information and verification</h2>
  <p>Some features are restricted by locality. You agree to provide truthful state, Local Government Area and community information. Where you request GPS-based verification, FixIt may use the location information your device provides, subject to your browser permission and our Privacy Policy. Verification confirms eligibility for specified locality-based functions; it is not a general identity certification. We may refer mismatches, unclear evidence or exceptional cases for administrative review.</p>
  <h2>4. Community reports and submitted content</h2>
  <p>You may submit reports about community needs and supporting information. You must have the right to submit any text, photograph, document or other material you provide. Reports should be factual, relevant, respectful and sufficiently specific to be assessed.</p>
  <ul><li>Do not knowingly submit false, misleading, fabricated, duplicate or malicious reports.</li><li>Do not submit another person's private information, confidential records or images without a lawful basis and appropriate permission.</li><li>Do not upload unlawful, defamatory, threatening, discriminatory, harassing, sexually exploitative or otherwise harmful material.</li><li>Do not impersonate a person, community, public institution or government representative.</li></ul>
  <p>To operate the service, you grant FixIt a non-exclusive, royalty-free licence to host, store, reproduce, display and process content you submit, only as reasonably needed to provide, secure, moderate and promote the platform and its community-accountability work. You retain ownership of your content. Public reports may be displayed without the report author's name to reduce the risk of harassment, but you should not assume that every detail in a report is anonymous.</p>
  <h2>5. Community support, challenges and voting</h2>
  <p>Support and challenge functions help communities assess reports. You must participate honestly and must not use multiple accounts, automation, coercion, inducements or coordinated deception to distort results. A report vote is one-time: after submitting Support or Challenge for a report, you cannot switch to the other choice. A challenge must include a genuine reason and comply with displayed limits.</p>
  <p>Each eligible verified account may cast one ballot in a poll. Individual ballot choices remain private. After voting, participants may view aggregate results while the poll is published. Demographic or geographic result groups with fewer than five ballots are suppressed to protect privacy. Civic polls and mock elections are research and participation exercises, not official elections, legally binding ballots or substitutes for voting administered by the relevant electoral authority. FixIt may correct, suspend or remove activity affected by suspected manipulation or technical error.</p>
  <h2>6. Government representatives and other special roles</h2>
  <p>Access to government-representative or other restricted roles is subject to application, evidence review and approval. Applying does not guarantee approval or confer authority to speak for a public institution. Approved representatives must keep their submitted contact and supporting information accurate, identify the capacity in which they act, and must not misrepresent government decisions or commitments. FixIt may suspend or revoke a role where eligibility or conduct is in question.</p>
  <h2>7. Points, streaks, badges and leaderboards</h2>
  <p>FixIt points are internal participation units. They are not cash, wages, deposits, investments, cryptocurrency, shares or guaranteed financial returns. Current eligible activities include a five-point daily visit claim once per Africa/Lagos calendar day; two points for a successfully recorded eligible poll ballot; three points for supporting an eligible report; one point for challenging an eligible report; and three points for a qualified referral after the referred member reaches eligible LGA or Community locality verification. Report-related rewards remain subject to report outcomes and may be reversed under the published rules.</p>
  <p>Main Streak recognises consecutive daily claims. Power Streak recognises consecutive WAT dates with at least one qualifying report vote, successful poll ballot or referral registration. A missed WAT calendar day resets the next streak to day one; there is no grace period or missed-day recovery. Main and Power Streak milestone rewards are separate from Daily Civic Tasks.</p>
  <p>Daily Civic Tasks present three shared tasks per WAT date. The first, second and third completed tasks award one, two and three additional points respectively, up to six task points per day. These are separate from the five-point daily visit claim. Completion is subject to server-verified eligibility and one completion per selected task per day.</p>
  <p>Badge tiers are Beginner (1 qualifying point), Contributor (1,000), Community Advocate (10,000), Change Maker (100,000), Community Champion (1,000,000), Ruby (10,000,000) and Diamond (10,000,000 plus 30 distinct first-place dates on the member's State leaderboard). Once earned, a badge is permanent and is not downgraded because points later fall or locality verification changes. Diamond evidence is based on State leaderboard first-place dates, not national first place.</p>
  <p>The National and State Civic Champions leaderboards are available to locality-verified members. Ranking considers qualifying points, best Main Streak, best Power Streak and distinct Power activity days. The leaderboard recognises platform participation and is not an official public award or proof that a report is true. FixIt may correct balances or activity records and reverse rewards associated with rejected, fraudulent or invalid activity under the applicable rules.</p>
  <p>The FixIt Token display is informational. Points conversion, cash redemption, external withdrawals, token transfers and external wallet connection are not currently available. Badge NFT minting is not currently unlocked. No token launch date, conversion rate, market value or financial return is promised.</p>
  <h2>8. Acceptable use and platform integrity</h2>
  <p>You must not interfere with the platform, attempt unauthorised access, probe or bypass security controls, scrape or harvest personal information, introduce malicious code, overload services, manipulate locality checks, or use FixIt for unlawful activity. You must not threaten, intimidate, harass or retaliate against other users, report subjects or public officials through the platform.</p>
  <h2>9. Moderation and enforcement</h2>
  <p>FixIt may review, label, restrict, reject, hide or remove content or activity that breaches these Terms, applicable law or platform rules. We may limit feature access, suspend accounts, revoke verification or special roles, or terminate access where reasonably necessary to protect users, communities or the integrity of the service. Where appropriate, we may provide an explanation or an opportunity to seek review. We may preserve or disclose information where required by law or necessary to address security, fraud or serious harm.</p>
  <h2>10. Account changes, inactivity and deletion</h2>
  <p>Profile information is subject to the current 180-day editing restriction and locality reverification requirements. You may request account deletion through the available account controls. Account credentials and directly linked personal profile information are removed according to the retention rules. Some community reports and public-interest records may remain with the author identity detached where reasonably necessary to preserve accountability, legal compliance or platform integrity. Some minimised audit or anti-abuse records may be retained for the period described in the Privacy Policy.</p>
  <h2>11. Availability and changes to the service</h2>
  <p>We aim to keep FixIt available and reliable, but do not guarantee uninterrupted, error-free or continuous access. Features may be changed, suspended or discontinued for maintenance, security, operational, legal or other legitimate reasons. We may update these Terms from time to time. The effective date above indicates when this version takes effect. Continued use after an update means you accept the revised Terms; if you disagree, stop using the service.</p>
  <h2>12. Third-party services and links</h2>
  <p>FixIt may rely on third-party services for hosting, authentication, communications, maps or other functions, and may link to external websites. Those services are governed by their own terms and privacy practices. We are not responsible for third-party services or content outside our reasonable control.</p>
  <h2>13. Intellectual property</h2>
  <p>FixIt and its branding, software, design, text and other platform materials are owned by or licensed to their respective rights holders and are protected by applicable intellectual-property laws. You may use the platform for its intended purpose, but must not copy, modify, distribute or commercially exploit platform materials except as permitted by law or with prior permission. This does not transfer ownership of content you submit.</p>
  <h2>14. Disclaimers and limitation of liability</h2>
  <p>FixIt provides a platform for community participation and information. We do not independently guarantee the accuracy of every user-submitted report, comment, claim or supporting document. Community votes are expressions of platform participation and do not establish the truth of a claim by themselves. FixIt does not guarantee government action, funding, project delivery or any particular outcome.</p>
  <p>To the extent permitted by applicable law, FixIt is not liable for indirect, incidental, special or consequential loss, loss of profits, data or goodwill, or decisions made in reliance on user-submitted content or third-party services. Nothing in these Terms excludes liability that cannot lawfully be excluded, including liability for fraud or for death or personal injury caused by negligence where such exclusion is prohibited.</p>
  <h2>15. Indemnity</h2>
  <p>To the extent permitted by law, you are responsible for losses and reasonable costs arising from your unlawful use of FixIt, your material breach of these Terms, or content you submit that infringes another person's rights. This does not apply to the extent a loss was caused by FixIt's own unlawful conduct.</p>
  <h2>16. Governing law and contact</h2>
  <p>These Terms are governed by the laws of the Federal Republic of Nigeria. Disputes relating to these Terms are subject to the jurisdiction of the competent courts of Nigeria, subject to any mandatory legal protections that apply.</p>
  <p>For questions, complaints or requests concerning these Terms, use the official contact channel published on the FixIt 9ja website.</p>
 </section>;
}

function PolicyPage({kind}:{kind:'privacy'|'cookies'}) {
 const privacy=kind==='privacy';
 return <section className="policy-page"><PageHeading eyebrow="FIXIT 9JA · TRANSPARENCY" title={privacy?'Privacy Policy':'Cookie Policy'} subtitle={privacy?'How FixIt collects, uses, protects and shares information.':'How FixIt uses browser storage and similar technologies.'}/><p><b>Effective date:</b> 28 December 2026</p>{privacy?<><h2>1. Who we are</h2><p>FixIt 9ja is a community participation platform intended to help people identify local needs, support credible reports, participate in civic research and monitor responses to community priorities.</p><h2>2. Information we collect</h2><ul><li>Account details such as name, email address and password authentication data.</li><li>Residence locality details: state, Local Government Area and community/neighbourhood.</li><li>Optional gender information, including “prefer not to say”, and date of birth stored privately and not shown on public profiles.</li><li>Locality verification evidence, GPS coordinates, GPS accuracy and capture time when you request location verification and grant browser location permission.</li><li>Reports, report evidence, support votes, challenges and reasons submitted by you.</li><li>Voting records and poll eligibility information. Individual ballots are private; published research results are aggregated.</li><li>Profile photographs you choose to upload, stored as cropped circular-profile images; private date-of-birth information you choose to provide; and video-guide playback progress used to validate optional learning tasks.</li><li>Basic technical and security information generated when the service operates, such as request logs and anti-abuse signals where enabled.</li><li>Reward activity needed to calculate daily claims, Main Streak, Power Streak, Daily Civic Tasks, referral qualification, badge awards and leaderboard positions.</li><li>Referral relationships and qualification status; public FixIt ID; badge/avatar selection; points-transfer records; and notification preferences and delivery status.</li><li>Optional appearance and session preferences, such as theme, interface style and automatic sign-out preference, stored locally where applicable.</li></ul><h2>3. Why we use information</h2><p>We use information to create and secure accounts; verify declared residence; determine geographic eligibility; prevent duplicate or fraudulent participation; publish community reports; count support and challenges; administer polls; produce aggregated civic research; operate the service; administer Daily Civic Tasks, daily claims, Main and Power Streaks, referral rewards, permanent badges and leaderboards; send eligible welcome and daily participation reminders; remember optional interface preferences; and investigate abuse or technical faults.</p><h2>4. Location and residence verification</h2><p>GPS is requested only when you initiate locality verification or when FixIt rechecks an existing pending request after you open the app. A location match is compared with the locality you declared and available official boundary data. A mismatch does not automatically change your declared residence. A resident who is temporarily away may remain pending for manual review and can be automatically verified after returning if the location check matches. Browser location permission can be denied; manual review may still be available.</p><h2>5. Voting and demographic privacy</h2><p>One eligible verified account may cast one ballot in each poll. Individual ballot choices remain private and are not displayed on public profiles. FixIt may analyse ballots in aggregate by option, optional gender and geographic area to understand participation patterns. Public demographic or geographic result groups with fewer than five ballots are suppressed. Results are not proof of an official election outcome and mock-election polls are not official elections.</p><h2>6. Public information</h2><p>Community reports and their affected locations, status, evidence and aggregate support information are intended to be visible to the public. Report authors are not publicly named as report attribution. Leaderboards show public FixIt IDs in masked form for other members and do not publish email addresses, Supabase identifiers or private locality details. Badge displays and public profile information are limited to the fields intended for public presentation. Do not include private addresses, identity numbers, sensitive personal information or information about another person without a lawful basis and appropriate consent. Your password and individual voting choice are not displayed publicly.</p><h2>7. Service providers and sharing</h2><p>FixIt uses Supabase for authentication, database and file storage; Vimeo for video-guide playback and playback-progress events; and GitHub Pages or its configured hosting provider to deliver the web application. Information may be processed by these providers to operate the service. FixIt does not sell personal information. Information may be disclosed where required by law, to protect users or the service, or when you choose to share a public report.</p><h2>8. Retention and account deletion</h2><p>We retain information while needed to operate the platform, meet accountability requirements, resolve disputes and protect integrity. When an account is deleted, account credentials and directly linked personal profile data are removed; reports may remain visible with the author identity detached so community records and report history are not erased. The deleted account email address is retained in a restricted anti-abuse record for seven days to prevent immediate recreation of the same account, then automatically deleted. Some audit or legally required records may be retained in a minimised form.</p><h2>9. Your choices and rights</h2><p>You may choose not to provide optional gender or date-of-birth information, decline GPS permission, avoid uploading a profile photograph, and request account deletion. Date of birth is stored privately and is not displayed on your public profile. You may contact FixIt through its official channels to ask about access, correction or privacy concerns. Some locality information is necessary to determine geographic participation eligibility.</p><h2>10. Security and children</h2><p>FixIt applies access controls and technical safeguards, but no online service can guarantee absolute security. The platform is designed for community participation by adults; minors should not create accounts or submit personal information without appropriate guardian involvement.</p><h2>11. Changes and contact</h2><p>This policy may be updated as FixIt develops. The current version will be published here. For privacy questions, use the contact channel published on the official FixIt 9ja website.</p></>:<><h2>1. What are cookies and local storage?</h2><p>Cookies and browser storage are small pieces of information saved by your browser. FixIt may use essential storage to maintain authentication, security and basic application preferences.</p><h2>2. What FixIt uses</h2><ul><li><b>Essential authentication storage:</b> Supabase authentication uses browser storage to maintain your signed-in session and refresh it securely.</li><li><b>Notice preference:</b> FixIt stores your choice that you have seen this notice so it does not appear on every visit.</li><li><b>Application operation:</b> The browser may cache static application files to improve loading and support the installed web app.</li><li><b>Interface preferences:</b> FixIt may use local browser storage to remember your selected Light/Dark theme, optional Liquid Glass appearance, tour prompt preference and other presentation settings.</li><li><b>Session preference:</b> If you enable automatic sign-out-on-close, a local preference is used to support that behaviour. This does not replace your device lock or account security.</li></ul><h2>3. Analytics and advertising</h2><p>The current FixIt application does not intentionally set advertising cookies or use cross-site advertising trackers. If analytics or optional tracking is introduced later, this policy and the consent controls will be updated before those technologies are enabled.</p><h2>4. Managing storage</h2><p>You can clear cookies and site data in your browser settings or sign out of FixIt. Clearing essential authentication storage may sign you out and require you to log in again. Blocking essential storage may prevent account features from working.</p><h2>5. Contact and updates</h2><p>For questions about browser storage, use the contact channel published on the official FixIt 9ja website. This policy may change when the technologies used by FixIt change.</p></>}</section>;
}

function ProfileEditModal({profile,onClose,onSaved,flash,required=false}:{profile:Profile;onClose:()=>void;onSaved:()=>void;flash:(s:string)=>void;required?:boolean}){const [name,setName]=useState(profile.display_name),[state,setState]=useState(profile.state),[lga,setLga]=useState(profile.lga),[community,setCommunity]=useState(profile.community||''),[busy,setBusy]=useState(false);async function submit(e:FormEvent){e.preventDefault();if(!supabase)return;setBusy(true);const {error}=await supabase.rpc('update_my_profile',{p_display_name:name.trim(),p_state:state,p_lga:lga,p_community:community});setBusy(false);if(error)flash(error.message);else onSaved()}return <div className="modal-backdrop" onMouseDown={onClose}><section className="modal auth-modal" onMouseDown={e=>e.stopPropagation()}>{!required&&<button className="modal-close" onClick={onClose}><X/></button>}<h2>{required?'Complete your FixIt profile':'Edit profile'}</h2>{required&&<><p>Please confirm your state, LGA and community before continuing. These details determine your locality eligibility.</p><div className="locality-signup-warning"><b>Important: use your current place of residence.</b><p>Enter the community where you currently live, not simply your hometown. You may use your hometown if you currently live there, or are presently there and wish to make it your FixIt locality. If you are visiting and choose to use that location, request and complete locality verification there before leaving.</p><p>Your declared locality determines which community reports, activities and location-based votes you can access. Do not enter a place where you do not reside.</p></div></>}<form className="report-form" onSubmit={submit}><label>Display name<input required value={name} onChange={e=>setName(e.target.value)}/></label><label>State<select required value={state} onChange={e=>{setState(e.target.value);setLga('');setCommunity('')}}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label><GeoLgaInput state={state} value={lga} onChange={v=>{setLga(v);setCommunity('')}} required/><GeoWardInput state={state} lga={lga} value={community} onChange={setCommunity} required/><div className="form-actions">{!required&&<button type="button" className="btn btn-outline" onClick={onClose}>Cancel</button>}<button className="btn btn-primary" disabled={busy}>{busy?'Saving…':required?'Complete profile':'Save profile'}</button></div></form></section></div>}

function GeoLgaInput({
 state,
 value,
 onChange,
 label='Local Government Area',
 required=false
}:{
 state:string;
 value:string;
 onChange:(v:string)=>void;
 label?:string;
 required?:boolean
}) {
 const [items,setItems]=useState<string[]>([]);
 const [search,setSearch]=useState(value);

 useEffect(()=>{
  setSearch(value);
 },[value,state]);

 useEffect(()=>{
  let live=true;

  if(!state||!supabase){
   setItems([]);
   return;
  }

  supabase.rpc('get_fixit_lgas',{p_state:state}).then(({data,error})=>{
   if(!live)return;
   if(error){
    setItems([]);
    return;
   }
   const lgas: string[] = ((data||[]) as Array<{lga_name?:string}>)
    .map((x)=>String(x.lga_name||'').trim())
    .filter((x): x is string => x.length>0);
   setItems(Array.from(new Set<string>(lgas)));
  });

  return()=>{live=false};
 },[state]);

 const filteredItems=items.filter(item=>
  item.toLowerCase().includes(search.trim().toLowerCase())
 );

 return (
  <label>
   {label}
   <input
    type="search"
    value={search}
    disabled={!state}
    placeholder={state?'Type to search available LGAs':'Select state first'}
    autoComplete="off"
    onChange={e=>setSearch(e.target.value)}
    aria-label="Search available Local Government Areas"
   />
   <select
    required={required}
    value={value}
    disabled={!state||items.length===0}
    onChange={e=>{
     onChange(e.target.value);
     setSearch(e.target.value);
    }}
   >
    <option value="">
     {!state?'Select state first':items.length===0?'No LGAs available':'Select your LGA'}
    </option>
    {filteredItems.map(item=>(
     <option key={item} value={item}>{item}</option>
    ))}
   </select>
   {state&&items.length>0&&filteredItems.length===0&&(
    <small>No matching LGA found in FixIt's database.</small>
   )}
  </label>
 );
}
function GeoWardInput({state,lga,value,onChange,required=false}:{state:string;lga:string;value:string;onChange:(v:string)=>void;required?:boolean}){const [items,setItems]=useState<string[]>([]);useEffect(()=>{let live=true;if(!state||!lga||!supabase){setItems([]);return}supabase.rpc('get_fixit_wards',{p_state:state,p_lga:lga}).then(({data})=>{if(live)setItems((data||[]).map((x:any)=>x.ward_name))});return()=>{live=false}},[state,lga]);return <label>Ward / community<select required={required} value={value} disabled={!lga} onChange={e=>onChange(e.target.value)}><option value="">{lga?'Choose ward/community':'Select LGA first'}</option>{items.map(x=><option key={x} value={x}>{x}</option>)}</select></label>}

function AuthModal({onClose,onNotice,initialMode}:{onClose:()=>void;onNotice:(s:string)=>void;initialMode?:'signup'|'login'|'forgot'|'recovery'}){const [mode,setMode]=useState<'signup'|'login'|'forgot'|'recovery'>(initialMode||'signup'),[email,setEmail]=useState(''),[password,setPassword]=useState(''),[confirmPassword,setConfirmPassword]=useState(''),[name,setName]=useState(''),[state,setState]=useState(''),[lga,setLga]=useState(''),[community,setCommunity]=useState(''),[gender,setGender]=useState(''),[referralCode,setReferralCode]=useState(()=>new URLSearchParams(window.location.search).get('ref')||''),[busy,setBusy]=useState(false),[showPassword,setShowPassword]=useState(false),[showConfirmPassword,setShowConfirmPassword]=useState(false);async function signInWithGoogle(){if(!supabase){onNotice('Connect Supabase to enable account access.');return}setBusy(true);try{if(referralCode.trim())localStorage.setItem('fixit-pending-referral-code',referralCode.trim().toUpperCase());const currentTab=window.location.hash.slice(1);if(currentTab)localStorage.setItem('fixit-current-tab',currentTab);const redirectUrl=new URL('/',window.location.origin);const {error}=await supabase.auth.signInWithOAuth({provider:'google',options:{redirectTo:redirectUrl.toString(),queryParams:{prompt:'select_account'}}});if(error)throw error;}catch(error){onNotice(error instanceof Error?error.message:'Google sign-in could not be started.');setBusy(false)}}async function submit(e:FormEvent){e.preventDefault();if(!supabase){onNotice('Connect Supabase to enable account access.');return}setBusy(true);try{if(mode==='signup'){const cleanReferral=referralCode.trim().toUpperCase();if(cleanReferral){const {data:validReferral,error:validationError}=await supabase.rpc('fixit_validate_referral_code',{p_code:cleanReferral});if(validationError)throw validationError;if(!validReferral)throw new Error('That referral code is not valid. Check it or leave the field empty to continue without a referral.')}const {error}=await supabase.auth.signUp({email,password,options:{emailRedirectTo:'https://fixit9ja.org/?auth=login',data:{display_name:name,state,lga,community,gender:gender||null,referral_code:cleanReferral||null}}});if(error)onNotice(/FIXIT_DELETED_EMAIL_COOLDOWN/i.test(error.message)?'You cannot sign up with this email.':error.message);else{localStorage.removeItem('fixit-pending-referral-code');onNotice('If this email can be registered, a confirmation message will be sent. Check your inbox and spam folder. If you already have an account, sign in or use Forgot password.')}}else if(mode==='login'){const {error}=await supabase.auth.signInWithPassword({email,password});if(error)onNotice(error.message);else{onNotice('Welcome back to FixIt.');onClose()}}else if(mode==='forgot'){const {error}=await supabase.auth.resetPasswordForEmail(email,{redirectTo:'https://fixit9ja.org/'});if(error)onNotice(error.message);else onNotice('If an account exists for that email, a password-reset link has been sent.')}else{if(password.length<8||password!==confirmPassword){onNotice('Passwords must match and contain at least 8 characters.');setBusy(false);return}const {data:assurance,error:assuranceError}=await supabase.auth.mfa.getAuthenticatorAssuranceLevel();if(assuranceError)throw assuranceError;if(assurance?.nextLevel==='aal2'&&assurance.currentLevel!=='aal2'){onNotice('Complete the authenticator verification prompt before updating your password.');setBusy(false);return}const {error}=await supabase.auth.updateUser({password});if(error)onNotice(error.message);else{onNotice('Password updated. You can now sign in.');setMode('login');setPassword('');setConfirmPassword('')}}}finally{setBusy(false)}}return <div className="modal-backdrop" onMouseDown={onClose}><div className="modal auth-modal" onMouseDown={e=>e.stopPropagation()}><button className="modal-close" onClick={onClose}><X/></button><div className="modal-brand"><img className="brand-mark" src={`${import.meta.env.BASE_URL}fixit-logo.png`} alt="FixIt logo" /><b>{mode==='login'?'Welcome back to FixIt':'Join FixIt'}</b></div><h2>{mode==='signup'?'Give your community a voice.':mode==='login'?'Welcome back.':mode==='forgot'?'Recover your account.':'Choose a new password.'}</h2><p>{mode==='signup'?'Create an account to report and support needs in your locality.':mode==='login'?'Sign in to continue to your community.':mode==='forgot'?'We will email you a secure password-reset link.':'Enter and confirm your new password.'}</p>{mode==='signup'&&<div className="auth-switch auth-switch-top">Already have an account? <button type="button" onClick={()=>setMode('login')}>Sign in</button></div>}{(mode==='signup'||mode==='login')&&<div className="oauth-entry"><button type="button" className="btn btn-google btn-full" onClick={()=>void signInWithGoogle()} disabled={busy}><svg viewBox="0 0 48 48" aria-hidden="true"><path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5Z"/><path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.91c-.58 2.96-2.25 5.48-4.73 7.18l7.64 5.93c4.46-4.12 7.16-10.19 7.16-17.58Z"/><path fill="#FBBC05" d="M10.53 28.59A14.4 14.4 0 0 1 9.75 24c0-1.59.27-3.13.76-4.59l-7.98-6.19A23.9 23.9 0 0 0 0 24c0 3.87.93 7.54 2.56 10.78l7.97-6.19Z"/><path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.9-5.87l-7.64-5.93c-2.12 1.43-4.84 2.28-8.26 2.28-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48Z"/></svg>{busy?'Connecting…':mode==='signup'?'Sign up with Google':'Sign in with Google'}</button><div className="oauth-divider"><span/>or continue with email<span/></div></div>}{mode==='signup'&&<div className="locality-signup-warning"><b>Important: use your current place of residence.</b><p>Enter the community where you currently live, not simply your hometown. You may use your hometown if you currently live there, or are presently there and wish to make it your FixIt locality. If you are visiting and choose to use that location, request and complete locality verification there before leaving.</p><p>Your declared locality determines which community reports, activities and location-based votes you can access. Do not enter a place where you do not reside.</p></div>}<form onSubmit={submit}>{mode==='signup'&&<><label>Full name<input required value={name} onChange={e=>setName(e.target.value)} placeholder="Your name"/></label><div className="form-grid"><label>State<select required value={state} onChange={e=>{setState(e.target.value);setLga('');setCommunity('')}}><option value="">Select state</option>{STATES.map(s=><option key={s[0]} value={s[1]}>{s[1]}</option>)}</select></label><GeoLgaInput state={state} value={lga} onChange={setLga} required/></div><GeoWardInput state={state} lga={lga} value={community} onChange={setCommunity} required/><label>Referral code (optional)<input value={referralCode} onChange={e=>setReferralCode(e.target.value.toUpperCase().replace(/[^A-Z0-9-]/g,'').slice(0,16))} placeholder="FX9-XXXXXXXXXXXX" autoComplete="off"/><small className="muted">If a friend shared a referral link, this field is filled automatically. You can also leave it blank.</small></label><label>Gender (optional)<select value={gender} onChange={e=>setGender(e.target.value)}><option value="">Select gender (optional)</option><option value="male">Male</option><option value="female">Female</option><option value="prefer_not_to_say">Prefer not to say</option></select><small className="muted">Optional. It does not affect locality verification or voting eligibility.</small></label></>}<label>Email address<input type="email" required value={email} onChange={e=>setEmail(e.target.value)} placeholder="you@example.com"/></label>{(mode==='signup'||mode==='login'||mode==='recovery')&&<label>Password<div className="password-input-wrap"><input type={showPassword?"text":"password"} required minLength={8} value={password} onChange={e=>setPassword(e.target.value)} placeholder="At least 8 characters"/><button type="button" className="password-visibility" aria-label={showPassword?"Hide password":"Show password"} title={showPassword?"Hide password":"Show password"} onClick={()=>setShowPassword(v=>!v)}>{showPassword?<EyeOff size={17}/>:<Eye size={17}/>}</button></div></label>}{mode==='recovery'&&<label>Confirm new password<div className="password-input-wrap"><input type={showConfirmPassword?"text":"password"} required minLength={8} value={confirmPassword} onChange={e=>setConfirmPassword(e.target.value)} placeholder="Repeat new password"/><button type="button" className="password-visibility" aria-label={showConfirmPassword?"Hide password":"Show password"} title={showConfirmPassword?"Hide password":"Show password"} onClick={()=>setShowConfirmPassword(v=>!v)}>{showConfirmPassword?<EyeOff size={17}/>:<Eye size={17}/>}</button></div></label>}<button className="btn btn-primary btn-full" disabled={busy}>{busy?'Please wait…':mode==='signup'?'Create account':mode==='login'?'Sign in':mode==='forgot'?'Send reset link':'Update password'}</button></form>{mode==='signup'&&<button type="button" className="inline-policy" onClick={async()=>{if(!supabase||!email){onNotice('Enter your email address first.');return}const {error}=await supabase.auth.resend({type:'signup',email,options:{emailRedirectTo:'https://fixit9ja.org/?auth=login'}});onNotice(error?error.message:'If confirmation is still pending, a new verification email has been requested.')}}>Resend confirmation email</button>}{mode==='login'&&<div className="auth-switch"><button type="button" onClick={()=>setMode('forgot')}>Forgot password?</button> · <button type="button" onClick={()=>setMode('signup')}>Create an account</button></div>}{(mode==='forgot'||mode==='recovery')&&<div className="auth-switch"><button type="button" onClick={()=>setMode('login')}>Back to sign in</button></div>}<small className="fine-print">By continuing, you agree to use FixIt responsibly and provide accurate community information. Read our <button type="button" className="inline-policy" onClick={()=>{onClose();window.dispatchEvent(new CustomEvent('fixit-open-policy',{detail:'privacy'}))}}>Privacy Policy</button> and <button type="button" className="inline-policy" onClick={()=>{onClose();window.dispatchEvent(new CustomEvent('fixit-open-policy',{detail:'cookies'}))}}>Cookie Policy</button> and <button type="button" className="inline-policy" onClick={()=>{onClose();window.dispatchEvent(new CustomEvent('fixit-open-policy',{detail:'terms'}))}}>Terms of Service</button>.</small></div></div>}
function ReportForm({profile,onDone,onCancel,flash}:{profile:Profile|null;onDone:()=>void;onCancel:()=>void;flash:(s:string)=>void}){
 const [title,setTitle]=useState(''),[description,setDescription]=useState(''),[category,setCategory]=useState(''),[reportMode,setReportMode]=useState<'verified_locality'|'outside_verified_locality'>('verified_locality'),[lga,setLga]=useState(profile?.lga||''),[community,setCommunity]=useState(profile?.community||''),[localityScope,setLocalityScope]=useState<'community'|'lga'|'state'>(profile?.locality_verification_level==='lga'?'lga':'community'),[people,setPeople]=useState(''),[urgency,setUrgency]=useState('medium'),[solution,setSolution]=useState(''),[files,setFiles]=useState<FileList|null>(null),[busy,setBusy]=useState(false),[duplicates,setDuplicates]=useState<any[]>([]),[duplicateBusy,setDuplicateBusy]=useState(false);
 const state=profile?.state||'';const outside=reportMode==='outside_verified_locality';const effectiveScope=outside?(lga.trim().toLowerCase()===String(profile?.lga||'').trim().toLowerCase()?'lga':'state'):localityScope;
 useEffect(()=>{if(outside){setCommunity('');setLocalityScope(lga.trim().toLowerCase()===String(profile?.lga||'').trim().toLowerCase()?'lga':'state')}else{setLga(profile?.lga||'');setCommunity(profile?.community||'');setLocalityScope(profile?.locality_verification_level==='lga'?'lga':'community')}},[reportMode,profile?.id]);
 async function checkDuplicates(){if(!supabase||title.trim().length<5||!state||!lga)return;setDuplicateBusy(true);const {data,error}=await supabase.rpc('get_nearby_duplicate_reports',{p_title:title.trim(),p_state:state,p_lga:lga,p_community:effectiveScope==='lga'?null:community});if(!error)setDuplicates(data||[]);setDuplicateBusy(false)}
 async function submit(e:FormEvent){
  e.preventDefault();
  if(!supabase||!profile){flash('Cloud account required to submit reports.');return}
  if(!profile.locality_verified){flash('Complete locality verification before submitting a report.');return}
  if(outside&&!community.trim()){flash('Select the exact community where this need exists.');return}

  let selectedFiles:File[]=[];
  try{
   selectedFiles=validatePublicEvidence(files,['image/jpeg','image/png','image/webp']);
  }catch(error){
   flash(error instanceof Error?error.message:'Invalid evidence file.');
   return;
  }

  setBusy(true);
  const paths:string[]=[];
  const cleanupEvidence=async()=>{
   if(!paths.length)return;
   try{
    const {error}=await supabase!.storage.from('need-evidence').remove(paths);
    if(error)console.warn('Evidence cleanup failed:',error.message);
   }catch(error){
    console.warn('Evidence cleanup failed:',error);
   }
  };

  try{
   for(const file of selectedFiles){
    const path=`${profile.id}/${crypto.randomUUID()}-${file.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;
    // Track the path before uploading so an interrupted response can still be cleaned up.
    paths.push(path);
    let uploaded=false;
    let lastError='Network request failed';

    for(let attempt=0;attempt<3;attempt++){
     try{
      const {error}=await supabase.storage.from('need-evidence').upload(path,file,{
       upsert:true,
       contentType:file.type,
       cacheControl:'3600'
      });
      if(!error){uploaded=true;break;}
      lastError=error.message;
      const status=Number((error as any).statusCode||0);
      // Retry rate limits and server failures; surface permanent client/auth/policy errors immediately.
      if(status!==0&&status!==429&&status<500)break;
     }catch(error){
      lastError=error instanceof Error?error.message:String(error);
     }
     if(attempt<2)await new Promise(resolve=>window.setTimeout(resolve,700*(attempt+1)));
    }

    if(!uploaded){
     await cleanupEvidence();
     throw new Error(`Could not upload "${file.name}" after 3 attempts. ${lastError}`);
    }
   }

   const reportCommunity=effectiveScope==='lga'&&!outside?null:community;
   const {error}=await supabase.from('needs').insert({
    reporter_id:profile.id,title,description,category,state,lga,
    community:reportCommunity,locality_scope:effectiveScope,report_mode:reportMode,
    people_affected:Number(people),urgency,suggested_solution:solution||null,evidence:paths
   });
   if(error){
    await cleanupEvidence();
    throw new Error(`Your report was not submitted: ${error.message}. Your form entries are still available; please try again.`);
   }

   // The report and its evidence references are now committed.
   onDone();
  }catch(error){
   flash(error instanceof Error?error.message:'Report submission failed. Your entries are still available; please try again.');
  }finally{
   setBusy(false);
  }
 }
 if(!profile?.locality_verified)return <div className="form-note"><Shield size={18}/><span>Locality verification is required before you can report a community need. Please verify your residence from My profile first.</span></div>;
 return <form className="report-form" onSubmit={submit}><div className="form-note"><Shield size={18}/><span>Reports are public. Do not include private addresses, personal medical details or sensitive information about individuals.</span></div><div className="form-section"><h3>Describe the community need</h3><label>Report title<input required maxLength={110} value={title} onChange={e=>setTitle(e.target.value)} onBlur={()=>void checkDuplicates()} placeholder="e.g. Community borehole is not working"/></label>{duplicateBusy&&<small className="muted">Checking for similar reports…</small>}{duplicates.length>0&&<div className="duplicate-warning"><b>Similar reports may already exist</b><p>Please review these reports before submitting. You can still continue if this is a separate need or a new development.</p>{duplicates.slice(0,4).map((d:any)=><div key={d.id}><b>{d.title}</b><small>{d.community||'LGA-wide'} · {d.lga}, {d.state} · {d.status}</small></div>)}</div>}<label>What is the need? <textarea required minLength={25} maxLength={2000} rows={4} value={description} onChange={e=>setDescription(e.target.value)} placeholder="Explain what is happening, where it is happening and how the community is affected."/></label><label>Category<select required value={category} onChange={e=>setCategory(e.target.value)}><option value="">Select a category</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select></label></div><div className="form-section"><h3>Where is the need?</h3><div className="report-mode-options"><label className="inline-check"><input type="radio" name="report-mode" checked={!outside} onChange={()=>setReportMode('verified_locality')}/> Need in my verified locality</label><label className="inline-check"><input type="radio" name="report-mode" checked={outside} onChange={()=>setReportMode('outside_verified_locality')}/> Need outside my verified locality (within my state)</label></div><div className="form-grid"><label>State<input value={state} readOnly aria-readonly="true"/></label>{outside?<GeoLgaInput state={state} value={lga} onChange={v=>{setLga(v);setCommunity('');setLocalityScope(v.trim().toLowerCase()===String(profile.lga).trim().toLowerCase()?'lga':'state')}} required/>:<label>Verified LGA<input value={profile.lga} readOnly aria-readonly="true"/></label>}</div>{outside?<><GeoWardInput state={state} lga={lga} value={community} onChange={setCommunity} required/><div className="form-note"><span>{effectiveScope==='lga'?'This community is within your verified LGA. Participation will be LGA-wide.':'This community is in another LGA within your state. Participation will be state-wide.'}</span></div></>:profile.locality_verification_level==='community'?<><label className="inline-check"><input type="checkbox" checked={localityScope==='lga'} onChange={e=>{setLocalityScope(e.target.checked?'lga':'community');setCommunity(e.target.checked?'':profile.community)}}/> This issue affects the entire LGA</label>{localityScope==='community'&&<label>Verified community<input value={profile.community} readOnly aria-readonly="true"/></label>}</>:<div className="form-note"><span>Your verification is at LGA level. This report will be LGA-wide. To report a need in another LGA, choose “outside my verified locality”.</span></div>}<label>Estimated number of people affected<input type="number" required min="1" max="100000000" value={people} onChange={e=>setPeople(e.target.value)} placeholder="e.g. 500"/></label></div><div className="form-section"><h3>Urgency and evidence</h3><label>How urgent is this need?<select value={urgency} onChange={e=>setUrgency(e.target.value)}><option value="low">Low — important but not time-sensitive</option><option value="medium">Medium — needs attention soon</option><option value="high">High — delay may cause significant harm</option><option value="critical">Critical — immediate risk to life or safety</option></select></label><label>Suggested solution (optional)<textarea rows={2} value={solution} onChange={e=>setSolution(e.target.value)} placeholder="What could help address this need?"/></label><label className="upload-box"><Upload size={20}/><span><b>Add photographs (optional)</b><small>Up to 5 public images, 4MB each (JPG, PNG or WEBP). Evidence is publicly viewable. Do not upload faces without consent, private documents, contact details or other personal information.</small></span><input type="file" accept="image/jpeg,image/png,image/webp" multiple onChange={e=>setFiles(e.target.files)}/></label>{files?.length?<small>{files.length} file(s) selected</small>:null}</div><div className="form-actions"><button type="button" className="btn btn-outline" onClick={onCancel}>Cancel</button><button className="btn btn-primary" disabled={busy||!lga||(outside&&!community)}>{busy?'Submitting…':'Submit community need'} <ArrowUpRight size={16}/></button></div></form>
}
function GovRepApplyPanel({
  profile,
  flash,
}: {
  profile: Profile;
  flash: (message: string) => void;
}) {
  const [open, setOpen] = useState(false);
  const [phone, setPhone] = useState("");
  const [body, setBody] = useState("");
  const [designation, setDesignation] = useState("");
  const [email, setEmail] = useState("");
  const [statement, setStatement] = useState("");
  const [files, setFiles] = useState<FileList | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!supabase || !profile || busy) return;

    const selectedFiles = Array.from(files ?? []);

    if (selectedFiles.length > 5) {
      flash("You can upload a maximum of five supporting documents.");
      return;
    }

    if (selectedFiles.some((file) => file.size > 10 * 1024 * 1024)) {
      flash("Each supporting document must be 10MB or smaller.");
      return;
    }

    if (phone.trim().length < 7 || body.trim().length < 2 ||
        designation.trim().length < 2 || statement.trim().length < 30) {
      flash("Please complete all required fields. Your application statement must contain at least 30 characters.");
      return;
    }

    setBusy(true);
    const uploadedPaths: string[] = [];

    try {
      for (const file of selectedFiles) {
        const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, "_");
        const path = `${profile.id}/${crypto.randomUUID()}-${safeName}`;

        const { error } = await supabase.storage
          .from("govrep-applications")
          .upload(path, file, { upsert: false });

        if (error) throw error;
        uploadedPaths.push(path);
      }

      const { error } = await supabase.rpc("submit_govrep_application", {
        p_whatsapp: phone.trim(),
        p_state: profile.state,
        p_government_body: body.trim(),
        p_designation: designation.trim(),
        p_official_email: email.trim() || null,
        p_document_paths: uploadedPaths,
        p_explanation: statement.trim(),
      });

      if (error) throw error;

      flash("Government Representative application submitted for admin review.");
      setOpen(false);
      setPhone("");
      setBody("");
      setDesignation("");
      setEmail("");
      setStatement("");
      setFiles(null);
    } catch (error) {
      if (uploadedPaths.length) {
        await supabase.storage
          .from("govrep-applications")
          .remove(uploadedPaths);
      }

      flash(error instanceof Error ? error.message : "Application could not be submitted.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="admin-list">
      <h3>Government Representative</h3>
      <p>
        Locality-verified residents may apply to represent a government office
        in their state. Admin approval is required.
      </p>
      <button className="btn btn-outline" onClick={() => setOpen(!open)}>
        {open ? "Close application" : "Apply to become a Government Representative"}
      </button>

      {open && (
        <form className="report-form" onSubmit={submit}>
          <p>Application state: <b>{profile.state}</b></p>

          <label>
            WhatsApp contact
            <input
              required
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              placeholder="+234..."
            />
          </label>

          <label>
            Government ministry, department, agency or office
            <input
              required
              value={body}
              onChange={(e) => setBody(e.target.value)}
              maxLength={180}
            />
          </label>

          <label>
            Official position / designation
            <input
              required
              value={designation}
              onChange={(e) => setDesignation(e.target.value)}
              maxLength={140}
            />
          </label>

          <label>
            Official government email (if available)
            <input
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
          </label>

          <label>
            Supporting documents (up to 5)
            <input
              type="file"
              accept="image/jpeg,image/png,application/pdf"
              multiple
              onChange={(e) => setFiles(e.target.files)}
            />
          </label>

          <label>
            Application statement
            <textarea
              required
              minLength={30}
              maxLength={2000}
              rows={4}
              value={statement}
              onChange={(e) => setStatement(e.target.value)}
            />
          </label>

          <button className="btn btn-primary" disabled={busy}>
            {busy ? "Submitting..." : "Submit application"}
          </button>
        </form>
      )}
    </div>
  );
}

function GovRepAdminQueue({profile,flash}:{profile:Profile|null;flash:(s:string)=>void}){const [rows,setRows]=useState<any[]>([]),[busy,setBusy]=useState(''),[docUrls,setDocUrls]=useState<Record<string,string[]>>({});useEffect(()=>{if(!supabase||profile?.role!=='admin')return;supabase.from('govrep_applications').select('*').order('created_at',{ascending:false}).then(async({data,error})=>{if(error){flash(error.message);return}setRows(data||[]);for(const row of data||[]){const urls:string[]=[];for(const path of row.supporting_document_paths||[]){const {data:signed}=await supabase!.storage.from('govrep-applications').createSignedUrl(path,3600);if(signed?.signedUrl)urls.push(signed.signedUrl)}setDocUrls(v=>({...v,[row.id]:urls}))}})},[profile?.id]);async function decide(id:string,decision:'approved'|'rejected'|'revoked'){if(!supabase)return;setBusy(id);const {error}=await supabase.rpc('review_govrep_application',{p_application_id:id,p_decision:decision,p_note:decision==='approved'?'Official representation verified by FixIt administrator.':null});if(error)flash(error.message);else{setRows(r=>r.map(x=>x.id===id?{...x,status:decision}:x));flash(`Government representative application ${decision}.`)}setBusy('')}if(profile?.role!=='admin')return null;return <div className="admin-list"><h3>Government representative applications</h3>{rows.map(r=><div className="admin-row" key={r.id}><div><b>{r.government_body} · {r.designation}</b><small>{r.state} · WhatsApp {r.whatsapp_contact} · {r.official_email||'No official email'} · {r.status}</small><small>{r.explanation}</small>{(docUrls[r.id]||[]).map((url,i)=><a key={url} href={url} target="_blank" rel="noreferrer">Supporting document {i+1}</a>)}{profile?.role==='admin'&&r.status==='rejected'&&r.reviewed_at&&Date.now()-new Date(r.reviewed_at).getTime()>90*24*60*60*1000&&(r.supporting_document_paths||[]).length>0&&<button className="btn btn-outline btn-small" disabled={busy===`cleanup-${r.id}`} onClick={async()=>{if(!supabase||!await fixitConfirm('This rejected application has been closed for over 90 days. Permanently delete its supporting documents? The application record will be retained.'))return;setBusy(`cleanup-${r.id}`);const paths=r.supporting_document_paths as string[];const {error:storageError}=await supabase.storage.from('govrep-applications').remove(paths);if(storageError){flash('Document cleanup failed: '+storageError.message);setBusy('');return}const {error:rowError}=await supabase.from('govrep_applications').update({supporting_document_paths:[]}).eq('id',r.id);if(rowError)flash('Documents were removed but the application record could not be updated: '+rowError.message);else{setRows(old=>old.map(x=>x.id===r.id?{...x,supporting_document_paths:[]}:x));setDocUrls(old=>({...old,[r.id]:[]}));flash('Expired supporting documents deleted; application record retained.')}setBusy('')}}>Delete expired supporting documents</button>}</div><div className="admin-actions">{r.status==='pending'&&<><button disabled={busy===r.id} onClick={()=>decide(r.id,'approved')}>Approve</button><button disabled={busy===r.id} onClick={()=>decide(r.id,'rejected')}>Reject</button></>}{r.status==='approved'&&<button disabled={busy===r.id} onClick={()=>decide(r.id,'revoked')}>Revoke approval</button>}</div></div>)}{!rows.length&&<p className="muted">No applications.</p>}</div>}
function GovRepClaims({need,profile,flash}:{need:Need;profile:Profile|null;flash:(s:string)=>void}){const [claims,setClaims]=useState<any[]>([]),[statement,setStatement]=useState(''),[claimStatus,setClaimStatus]=useState('under_review'),[files,setFiles]=useState<FileList|null>(null),[busy,setBusy]=useState(false),[summaries,setSummaries]=useState<Record<string,any>>({});async function load(){if(!supabase)return;const {data,error}=await supabase.from('govrep_claims').select('*').eq('need_id',need.id).order('created_at',{ascending:false});if(error){flash(error.message);return}setClaims(data||[]);if(profile?.locality_verified){for(const c of data||[]){const {data:summary}=await supabase.rpc('get_govrep_claim_vote_summary',{p_claim_id:c.id});if(summary)setSummaries(v=>({...v,[c.id]:summary}))}}}useEffect(()=>{void load()},[need.id,profile?.id]);async function submit(e:FormEvent){e.preventDefault();if(!supabase||!profile)return;setBusy(true);try{const paths:string[]=[];for(const file of validatePublicEvidence(files,['image/jpeg','image/png','image/webp','application/pdf'])){const path=`${profile.id}/${crypto.randomUUID()}-${file.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error}=await supabase.storage.from('govrep-claim-evidence').upload(path,file,{upsert:false});if(error)throw error;paths.push(path)}const {error}=await supabase.rpc('submit_govrep_claim',{p_need_id:need.id,p_claim_status:claimStatus,p_statement:statement,p_evidence_paths:paths});if(error)throw error;setStatement('');flash('Government response published.');await load()}catch(e){flash(e instanceof Error?e.message:'Could not publish government response.')}finally{setBusy(false)}}async function vote(id:string,value:string){if(!supabase)return;const {error}=await supabase.rpc('vote_govrep_claim',{p_claim_id:id,p_vote:value});if(error)flash(error.message);else{flash('Your assessment has been recorded.');const {data}=await supabase.rpc('get_govrep_claim_vote_summary',{p_claim_id:id});if(data)setSummaries(v=>({...v,[id]:data}))}}const canClaim=profile?.locality_verified&&profile?.role==='govrep'&&profile.state?.toLowerCase()===need.state?.toLowerCase();return <section className="admin-list"><h3>Government response and public assessment</h3>{claims.map(c=>{const v=summaries[c.id]||{};return <article className="admin-row" key={c.id}><div><b>{String(c.claim_status).replace(/_/g,' ')}</b><small>{c.statement}</small><small>{new Date(c.created_at).toLocaleString()}</small>{(c.evidence_paths||[]).map((path:string,i:number)=>{return <a key={path} href={supabase!.storage.from('govrep-claim-evidence').getPublicUrl(path).data.publicUrl} target="_blank" rel="noreferrer">Evidence {i+1}</a>})}<small>{v.true??'—'} True · {v.false??'—'} False · {v.no_evidence??'—'} No evidence</small></div>{profile?.locality_verified&&!v.my_vote&&<div className="admin-actions"><button onClick={()=>vote(c.id,'true')}>True</button><button onClick={()=>vote(c.id,'false')}>False</button><button onClick={()=>vote(c.id,'no_evidence')}>No evidence</button></div>}{v.my_vote&&<small>Your assessment: {v.my_vote}</small>}</article>})}{!claims.length&&<p className="muted">No government response submitted.</p>}{canClaim&&<form className="report-form" onSubmit={submit}><h4>Submit an official government response</h4><label>Response status<select value={claimStatus} onChange={e=>setClaimStatus(e.target.value)}><option value="completed">Completed — fixed or provided</option><option value="in_progress">In progress — work commenced</option><option value="under_review">Under review — being investigated</option><option value="acknowledged">Acknowledged — no action yet</option></select></label><label>Official update<textarea required minLength={10} maxLength={2000} rows={3} value={statement} onChange={e=>setStatement(e.target.value)}/></label><div className="form-note"><Shield size={18}/><span>Evidence uploaded here is publicly viewable. Upload only material intended for public release. Remove personal contact details, signatures, account numbers and confidential information. Up to 5 files, 4MB each (JPG, PNG, WEBP or PDF).</span></div><label>Evidence documents or photographs<input type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf" onChange={e=>setFiles(e.target.files)}/></label><button className="btn btn-primary" disabled={busy}>{busy?'Publishing…':'Publish government response'}</button></form>}</section>}
function ReportMilestones({needId}:{needId:string}){const [rows,setRows]=useState<any[]>([]),[updates,setUpdates]=useState<Record<string,any[]>>({});useEffect(()=>{let live=true;(async()=>{if(!supabase)return;const {data}=await supabase.from('need_milestones').select('*').eq('need_id',needId).order('created_at',{ascending:true});if(!live)return;setRows(data||[]);if(data?.length){const {data:history}=await supabase.from('need_milestone_updates').select('*').in('milestone_id',data.map((m:any)=>m.id)).order('created_at',{ascending:true});if(live){const grouped:Record<string,any[]>={};(history||[]).forEach((u:any)=>(grouped[u.milestone_id]??=[]).push(u));setUpdates(grouped)}}})();return()=>{live=false}},[needId]);if(!rows.length)return null;return <section className="admin-list"><h3>Report progress and milestones</h3>{rows.map(m=><article className="admin-row" key={m.id}><div><b>{m.title}</b><small>{m.description}</small><small>{m.status.replace('_',' ')}{m.target_date?' · Target '+new Date(m.target_date).toLocaleDateString():''}{m.completed_at?' · Completed '+new Date(m.completed_at).toLocaleDateString():''}</small>{(m.evidence_paths||[]).map((path:string,i:number)=><a key={path} href={supabase!.storage.from('report-milestone-evidence').getPublicUrl(path).data.publicUrl} target="_blank" rel="noreferrer">Milestone evidence {i+1}</a>)}{(updates[m.id]||[]).map(u=><div className="milestone-update" key={u.id}><small>{new Date(u.created_at).toLocaleString()}</small><p>{u.update_text}</p>{(u.evidence_paths||[]).map((path:string,i:number)=><a key={path} href={supabase!.storage.from('report-milestone-evidence').getPublicUrl(path).data.publicUrl} target="_blank" rel="noreferrer">Update evidence {i+1}</a>)}</div>)}</div></article>)}</section>}

function MilestoneAdmin({needs,profile,flash}:{needs:Need[];profile:Profile|null;flash:(s:string)=>void}){
 const [needId,setNeedId]=useState(''),[title,setTitle]=useState(''),[description,setDescription]=useState(''),[status,setStatus]=useState('planned'),[targetDate,setTargetDate]=useState(''),[files,setFiles]=useState<FileList|null>(null),[rows,setRows]=useState<any[]>([]),[updates,setUpdates]=useState<Record<string,any[]>>({}),[updateText,setUpdateText]=useState<Record<string,string>>({}),[updateFiles,setUpdateFiles]=useState<Record<string,FileList|null>>({}),[busy,setBusy]=useState(false);
 useEffect(()=>{if(!supabase||!needId)return;void reload()},[needId]);
 if(profile?.role!=='admin')return null;
 async function reload(){if(!supabase||!needId)return;const {data,error}=await supabase.from('need_milestones').select('*').eq('need_id',needId).order('created_at');if(error){flash(error.message);return}setRows(data||[]);if(data?.length){const {data:history}=await supabase.from('need_milestone_updates').select('*').in('milestone_id',data.map((m:any)=>m.id)).order('created_at');const grouped:Record<string,any[]>={};(history||[]).forEach((u:any)=>(grouped[u.milestone_id]??=[]).push(u));setUpdates(grouped)}else setUpdates({})}
 async function upload(files:FileList|null){if(!supabase||!profile)return [];const paths:string[]=[];for(const f of validatePublicEvidence(files,['image/jpeg','image/png','image/webp','application/pdf'])){const path=`${profile.id}/${crypto.randomUUID()}-${f.name.replace(/[^a-zA-Z0-9._-]/g,'_')}`;const {error}=await supabase.storage.from('report-milestone-evidence').upload(path,f,{upsert:false});if(error)throw error;paths.push(path)}return paths}
 async function add(e:FormEvent){e.preventDefault();if(!supabase||!profile||!needId)return;setBusy(true);try{const evidence=await upload(files);const {error}=await supabase.from('need_milestones').insert({need_id:needId,title,description,status,target_date:targetDate||null,evidence_paths:evidence,created_by:profile.id,updated_by:profile.id,completed_at:status==='completed'?new Date().toISOString():null});if(error)throw error;flash('Milestone published.');setTitle('');setDescription('');setTargetDate('');setFiles(null);await reload()}catch(e){flash(e instanceof Error?e.message:'Milestone could not be saved.')}finally{setBusy(false)}}
 async function update(id:string,patch:Record<string,unknown>){if(!supabase||!profile)return;const {error}=await supabase.from('need_milestones').update({...patch,updated_by:profile.id,updated_at:new Date().toISOString()}).eq('id',id);if(error)flash(error.message);else{flash('Milestone updated.');await reload()}}
 async function addUpdate(id:string){if(!supabase||!profile)return;const text=updateText[id]?.trim();if(!text||text.length<5){flash('Progress update must contain at least five characters.');return}setBusy(true);try{const evidence=await upload(updateFiles[id]||null);const {error}=await supabase.from('need_milestone_updates').insert({milestone_id:id,update_text:text,evidence_paths:evidence,created_by:profile.id});if(error)throw error;setUpdateText(v=>({...v,[id]:''}));setUpdateFiles(v=>({...v,[id]:null}));flash('Milestone progress update published.');await reload()}catch(e){flash(e instanceof Error?e.message:'Progress update could not be saved.')}finally{setBusy(false)}}
 async function remove(id:string){if(!supabase||!await fixitConfirm('Delete this milestone and its progress history?'))return;const {error}=await supabase.from('need_milestones').delete().eq('id',id);if(error)flash(error.message);else{flash('Milestone deleted.');await reload()}}
 return <div className="admin-list"><h3>Manage report milestones</h3><form className="report-form" onSubmit={add}><label>Report<select required value={needId} onChange={e=>setNeedId(e.target.value)}><option value="">Select report</option>{needs.map(n=><option key={n.id} value={n.id}>{n.title} — {n.lga}, {n.state}</option>)}</select></label><label>Milestone title<input required value={title} onChange={e=>setTitle(e.target.value)} maxLength={140}/></label><label>Description<textarea required value={description} onChange={e=>setDescription(e.target.value)} minLength={3} maxLength={2000}/></label><div className="form-grid"><div className="fixit-date-form-field"><span>Target date</span><button type="button" className="fixit-date-trigger" onClick={async()=>{const value=await fixitPrompt('Choose the milestone target date.',targetDate,{title:'Milestone target date',label:'Target date',inputType:'date'});if(value!==null)setTargetDate(value)}}>{targetDate?new Date(`${targetDate}T12:00:00`).toLocaleDateString():'Choose date'}</button></div><label>Status<select value={status} onChange={e=>setStatus(e.target.value)}><option value="planned">Planned</option><option value="in_progress">In progress</option><option value="completed">Completed</option><option value="blocked">Blocked</option></select></label></div><div className="form-note"><Shield size={18}/><span>Milestone evidence is publicly viewable. Upload only material intended for public release; redact personal contact details, signatures, account numbers and confidential information. Up to 5 files, 4MB each (JPG, PNG, WEBP or PDF).</span></div><label>Evidence files (optional)<input type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf" onChange={e=>setFiles(e.target.files)}/></label><button className="btn btn-primary" disabled={busy||!needId}>{busy?'Publishing…':'Create milestone'}</button></form>{rows.map(m=><div className="admin-row milestone-editor" key={m.id}><div><MilestoneEditor row={m} onSave={patch=>update(m.id,patch)} onDelete={()=>remove(m.id)}/><div className="milestone-progress-form"><textarea rows={2} placeholder="Add a progress update…" value={updateText[m.id]||''} onChange={e=>setUpdateText(v=>({...v,[m.id]:e.target.value}))}/><input type="file" multiple accept="image/jpeg,image/png,image/webp,application/pdf" onChange={e=>setUpdateFiles(v=>({...v,[m.id]:e.target.files}))}/><button disabled={busy} onClick={()=>void addUpdate(m.id)}>Publish progress update</button></div>{(updates[m.id]||[]).map(u=><small key={u.id}>{new Date(u.created_at).toLocaleDateString()} · {u.update_text}</small>)}</div></div>)}</div>
}

function MilestoneEditor({row,onSave,onDelete}:{row:any;onSave:(patch:Record<string,unknown>)=>void;onDelete:()=>void}){const [title,setTitle]=useState(row.title),[description,setDescription]=useState(row.description),[status,setStatus]=useState(row.status);return <div className="admin-row milestone-editor"><div><input aria-label="Milestone title" value={title} onChange={e=>setTitle(e.target.value)}/><textarea aria-label="Milestone update" value={description} onChange={e=>setDescription(e.target.value)} rows={2}/></div><div className="admin-actions"><select value={status} onChange={e=>setStatus(e.target.value)}><option value="planned">Planned</option><option value="in_progress">In progress</option><option value="completed">Completed</option><option value="blocked">Blocked</option></select><button onClick={()=>onSave({title,description,status,completed_at:status==='completed'?new Date().toISOString():null})}>Save</button><button onClick={onDelete}>Delete</button></div></div>}


function NeedModal({need,profile,vote,votes,close}:{need:Need;profile:Profile|null;vote:(n:Need,t:VoteType)=>void;votes:Record<string,VoteType>;close:()=>void}){return <div className="modal-backdrop" onMouseDown={close}><div className="modal need-modal" onMouseDown={e=>e.stopPropagation()}><button className="modal-close" onClick={close}><X/></button><span className="category-tag">{need.category}</span><h2>{need.title}</h2><span className="need-location"><MapPin size={15}/>{need.community ? `${need.community} · ` : ''}{need.locality_scope==='state'?'State-wide':need.locality_scope==='lga'?'LGA-wide':'Community-wide'} · {need.lga}, {need.state}</span><div className="reporter-reputation"><PublicBadge userId={need.reporter_id}/></div><p>{need.description}</p>{need.evidence&&need.evidence.length>0&&<div className="need-evidence-gallery">{need.evidence.map((path,i)=>{const url=supabase?.storage.from('need-evidence').getPublicUrl(path).data.publicUrl;return url?<a key={path} href={url} target="_blank" rel="noreferrer"><img src={url} alt={`Report evidence ${i+1}`} loading="lazy"/></a>:null})}</div>}<GovRepClaims need={need} profile={profile} flash={(message)=>void fixitAlert(message)}/><ReportMilestones needId={need.id}/><ReportStatusHistory reportId={need.id}/><div className="detail-grid"><div><small>People affected (estimate)</small><b>{need.people_affected.toLocaleString()}</b></div><div><small>Urgency reported</small><b>{need.urgency}</b></div><div><small>Community support</small><b>{need.weighted_support_count??need.support_count??0}</b></div><div><small>Challenges</small><b>{need.challenge_count||0}</b></div></div><div className="modal-status"><span className={`status-pill ${['verified','verified_qualified'].includes(need.status)?'verified':'pending'}`}>{statusLabel[need.status]}</span><small>Community votes indicate local support; they do not replace independent verification.</small></div><div className="modal-votes"><button className="btn btn-primary" onClick={()=>vote(need,'support')}><ThumbsUp size={16}/> Support this need</button><button className="btn btn-outline" onClick={()=>vote(need,'challenge')}><ThumbsDown size={16}/> Challenge report</button></div>{!profile&&<small>Sign in and verify your locality to vote.</small>}</div></div>}
function AdminPanel({profile,needs,flash,refresh}:{profile:Profile|null;needs:Need[];flash:(s:string)=>void;refresh:()=>void}){const [busy,setBusy]=useState(''),[requests,setRequests]=useState<any[]>([]),[requestsError,setRequestsError]=useState(''),[requestsLoading,setRequestsLoading]=useState(false);useEffect(()=>{if(profile?.role!=='admin'||!supabase)return;supabase.auth.mfa.getAuthenticatorAssuranceLevel().then(({data})=>{if(data?.currentLevel==='aal2')supabase!.rpc('run_fixit_admin_maintenance').then(({data:result,error})=>{if(error)flash('Admin maintenance: '+error.message);else if(Number(result?.closed_stale_locality_requests||0)>0)flash(`${result.closed_stale_locality_requests} stale locality request(s) closed.`)})})},[profile?.id]);async function loadRequests(){
 if(!supabase||!profile||!['admin','verifier','moderator'].includes(profile.role))return;
 setRequestsLoading(true);setRequestsError('');
 const {data,error}=await supabase.from('locality_verification_requests').select('*').eq('status','pending').order('created_at',{ascending:true});
 if(error){setRequests([]);setRequestsError(error.message);setRequestsLoading(false);return}
 const rows=data||[];
 if(!rows.length){setRequests([]);setRequestsLoading(false);return}
 if(profile.role!=='admin'){setRequests(rows.map((r:any)=>({...r,profiles:null})));setRequestsLoading(false);return;}
 const ids=[...new Set(rows.map((r:any)=>r.user_id))];
 const {data:people,error:peopleError}=await supabase.from('profiles').select('id,display_name').in('id',ids);
 if(peopleError){setRequestsError('Applicant names could not be loaded: '+peopleError.message);setRequests(rows.map((r:any)=>({...r,profiles:null})))}
 else {const byId=new Map((people||[]).map((p:any)=>[p.id,p]));setRequests(rows.map((r:any)=>({...r,profiles:byId.get(r.user_id)||null})))}
 setRequestsLoading(false);
}
useEffect(()=>{loadRequests()},[profile]);async function update(id:string,status:string){if(!supabase||!profile)return;setBusy(id);const {error}=await supabase.from('needs').update({status,verification_score:status==='verified'?85:0,verified_at:status==='verified'?new Date().toISOString():null,verified_by:status==='verified'?profile.id:null}).eq('id',id);if(error)flash(error.message);else{flash('Report status updated.');if(status==='verified'||status==='verified_qualified'){const {error:pushError}=await supabase.functions.invoke('push-campaign',{body:{type:'report',report_id:id}});if(pushError)flash('Report verified, but push notification could not be sent: '+pushError.message)}refresh()}setBusy('')}async function reviewLocality(id:string,approve:boolean){if(!supabase)return;setBusy(id);const {data,error}=await supabase.rpc('review_locality_request',{p_request_id:id,p_approve:approve,p_note:approve?'Locality verified by FixIt staff.':'Unable to verify the submitted locality.'});if(error)flash(error.message);else{flash(data?.message||'Locality request reviewed.');setRequests(r=>r.filter(x=>x.id!==id))}setBusy('')}if(!profile||!['admin','verifier','moderator'].includes(profile.role))return <div className="impact-empty"><Shield size={30}/><h3>Restricted workspace</h3><p>This area is available only to authorised FixIt personnel.</p></div>;return <><PageHeading eyebrow="FIXIT OPERATIONS" title="Admin workspace" subtitle="Review reports, locality requests and manage the community needs pipeline."/>{profile.role==='admin'&&<><AdminOverview flash={flash}/><details className="admin-tool-group" open><summary>Guides & help</summary><CompleteGuideAdmin profile={profile} flash={flash}/><VideoGuideManager isAdmin={profile.role==='admin'} flash={flash}/></details><details className="admin-tool-group"><summary>Rewards & referrals</summary><CivicSafetyQuizAdmin flash={flash}/><RewardsAdminControls flash={flash}/><PointsTransferAdmin flash={flash}/><ReferralAdminQueue flash={flash}/></details><details className="admin-tool-group"><summary>Communications</summary><PushAnnouncementsAdmin flash={flash}/><EmailAnnouncementAdmin flash={flash}/></details></>}<details className="admin-tool-group" open><summary>Reports & locality verification</summary><div className="admin-summary"><Stat icon={<ClipboardList/>} label="All reports" value={String(needs.length)} detail="Loaded reports"/><Stat icon={<BadgeCheck/>} label="Verified" value={String(needs.filter(n=>n.status==='verified'||n.status==='verified_qualified').length)} detail="Passed review"/></div><div className="admin-list"><h3>Locality verification requests ({requests.length})</h3>
{requestsLoading&&<p className="muted">Loading locality requests…</p>}
{requestsError&&<div className="form-note"><span>{requestsError}</span><button className="btn btn-outline" onClick={loadRequests}>Retry</button></div>}{requests.map(r=><div className="admin-row" key={r.id}><div><b>{r.applicant_name||'FixIt member'} · {r.community}</b><small>{r.lga}, {r.state} · {r.evidence_note}</small></div><div className="admin-actions"><button disabled={busy===r.id} onClick={()=>reviewLocality(r.id,true)}><Check size={14}/> Approve</button><button disabled={busy===r.id} onClick={()=>reviewLocality(r.id,false)}><X size={14}/> Reject</button></div></div>)}{!requestsLoading&&!requestsError&&!requests.length&&<p className="muted">No pending locality requests.</p>}</div></details><details className="admin-tool-group"><summary>People & roles</summary><GovRepAdminQueue profile={profile} flash={flash}/><VolunteerAdminQueue profile={profile} flash={flash}/></details><details className="admin-tool-group"><summary>Donations & impact</summary><DonationManagement profile={profile} flash={flash}/><MilestoneAdmin needs={needs} profile={profile} flash={flash}/></details><details className="admin-tool-group"><summary>Security & operations</summary>{profile.role==='admin'&&<><FixAIReindexAdmin/><FixAISocialCollectorAdmin/></>}<AdminOperations needs={needs} profile={profile} flash={flash} refresh={refresh}/></details></>}
