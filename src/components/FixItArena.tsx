import {useCallback,useEffect,useMemo,useRef,useState} from 'react';
import {ArrowLeft,ArrowRight,BookOpen,Clock3,Copy,Gamepad2,Link2,LoaderCircle,Medal,Play,RefreshCw,Swords,Users,Wifi,WifiOff,X} from 'lucide-react';
import {supabase} from '../lib/supabase';
import './fixit-arena.css';

type Track='art'|'science'|'hybrid';
type Mode='daily'|'friends';
type Question={id:string;category:string;subcategory:string;question_text:string;options:Record<string,string>;difficulty:string};
type Session={id:string;status:string;track:Track;question_count:number;current_index:number;started_at:string|null;opponent_name?:string|null;invite_code?:string|null;score?:number};
type Props={userId:string|null;state:string;verified:boolean;flash:(message:string)=>void;view?:'arena'|'leaderboard'};
const trackLabel:Record<Track,string>={art:'Art & Humanities',science:'Science',hybrid:'Hybrid'};
const letters=['A','B','C','D'];

export function FixItArena({userId,state,verified,flash,view='arena'}:Props){
 const [track,setTrack]=useState<Track>('hybrid');
 const [joined,setJoined]=useState(false);
 const [mode,setMode]=useState<Mode>('daily');
 const [session,setSession]=useState<Session|null>(null);
 const [question,setQuestion]=useState<Question|null>(null);
 const [questionIds,setQuestionIds]=useState<string[]>([]);
 const [seconds,setSeconds]=useState(50);
 const [busy,setBusy]=useState(false);
 const [inviteUrl,setInviteUrl]=useState('');
 const [inviteCode,setInviteCode]=useState('');
 const [questionCount,setQuestionCount]=useState<15|25|50>(15);
 const [answer,setAnswer]=useState<string|null>(null);
 const [result,setResult]=useState<{score:number;total:number;status:string}|null>(null);
 const [dailyCompletion,setDailyCompletion]=useState<{score:number;total:number}|null>(null);
 const invalidatedSessions=useRef(new Set<string>());
 const [opponentReady,setOpponentReady]=useState(false);
 const [isInviteOwner,setIsInviteOwner]=useState(false);
 const [connection,setConnection]=useState<'online'|'offline'>('online');
 const [leaderboard,setLeaderboard]=useState<any[]>([]);
 const [personalStats,setPersonalStats]=useState<any>({periods:[],records:[]});
 const [personalRanks,setPersonalRanks]=useState<{national:any|null;state:any|null}>({national:null,state:null});
 const [scope,setScope]=useState<'national'|'state'>('national');
 const [friendCodeInput,setFriendCodeInput]=useState('');
 const [now,setNow]=useState(Date.now());
 const localDate=new Date(now).toLocaleDateString('en-CA',{timeZone:'Africa/Lagos'});
 const canPlay=!!userId&&verified;
 useEffect(()=>{const code=new URLSearchParams(window.location.search).get('arena_invite');if(code)setFriendCodeInput(code.toUpperCase())},[]);
 const loadMembership=useCallback(async()=>{if(!supabase||!userId)return;const {data,error}=await supabase.from('arena_members').select('track,is_active').eq('user_id',userId).maybeSingle();if(!error&&data){setTrack(data.track as Track);setJoined(!!data.is_active)}},[userId]);
 const loadBoard=useCallback(async()=>{if(!supabase||!verified||view!=='leaderboard')return;const {data,error}=await supabase.rpc('arena_get_leaderboard',{p_scope:scope,p_state:scope==='state'?state:null});if(error){flash(error.message);return}setLeaderboard(data||[])},[verified,view,scope,state,flash]);
 const loadPersonalStats=useCallback(async()=>{if(!supabase||!userId||!joined||view!=='arena')return;const [periods,records,nationalRank,stateRank]=await Promise.all([supabase.from('arena_period_scores').select('period_type,period_start,period_end,total_score,completed_days').eq('user_id',userId).order('period_start',{ascending:false}).limit(6),supabase.from('arena_personal_records').select('record_type,best_score,period_start,period_end,achieved_at').eq('user_id',userId),supabase.rpc('arena_get_personal_rank',{p_scope:'national',p_state:null}),state?supabase.rpc('arena_get_personal_rank',{p_scope:'state',p_state:state}):Promise.resolve({data:null,error:null})]);if(!periods.error&&!records.error)setPersonalStats({periods:periods.data||[],records:records.data||[]});setPersonalRanks({national:nationalRank.data?.[0]||null,state:stateRank.data?.[0]||null})},[userId,joined,view,state]);

 useEffect(()=>{if(view==='leaderboard')void loadBoard();else void loadPersonalStats()},[view,loadBoard,loadPersonalStats]);
 useEffect(()=>{const timer=window.setInterval(()=>setNow(Date.now()),1000);return()=>window.clearInterval(timer)},[]);
 useEffect(()=>{const update=()=>setConnection(navigator.onLine?'online':'offline');window.addEventListener('online',update);window.addEventListener('offline',update);return()=>{window.removeEventListener('online',update);window.removeEventListener('offline',update)}},[]);
 const join=async()=>{if(!supabase||!userId)return;setBusy(true);const {error}=await supabase.rpc('arena_join',{p_track:track});setBusy(false);if(error){flash(error.message);return}setJoined(true);flash('You have joined FixIt Arena.');};
 const leave=async()=>{if(!supabase)return;const {error}=await supabase.rpc('arena_leave');if(error)flash(error.message);else{setJoined(false);setSession(null);flash('You have left FixIt Arena.')}};
 const loadQuestion=useCallback(async(s:Session,ids:string[],index:number,remainingSeconds=50)=>{
  if(!supabase)return;
  let id=ids[index];
  let timeLeft=remainingSeconds;
  let currentIndex=index;
  if(mode==='friends'){
   const {data:round,error:roundError}=await supabase.rpc('arena_friend_round_state',{p_session_id:s.id});
   if(roundError){flash(roundError.message);return}
   if(round?.status==='completed'||round?.status==='forfeited'||!round?.question_id){
    setQuestion(null);
    setSession(prev=>prev?{...prev,status:round?.status||prev.status}:prev);
    return;
   }
   id=String(round.question_id);
   currentIndex=Number(round.index??index);
   timeLeft=Number(round.remaining_seconds??50);
   setSession(prev=>prev?{...prev,current_index:currentIndex}:prev);
  }else{
   if(!id){setQuestion(null);return}
   const {error:presentError}=await supabase.rpc('arena_present_question',{p_session_id:s.id,p_question_id:id});
   if(presentError){flash(presentError.message);return}
  }
  if(!id){setQuestion(null);return}
  const {data,error}=await supabase.from('arena_questions').select('id,category,subcategory,question_text,options,difficulty').eq('id',id).single();
  if(error){flash(error.message);return}
  setQuestion(data as Question);
  if(mode==='friends'){const {data:round}=await supabase.rpc('arena_friend_round_state',{p_session_id:s.id});setAnswer(round?.already_answered?(round.my_timed_out?'__timeout__':(round.my_answer||'__answered__')):null)}else setAnswer(null);
  setSeconds(Math.max(1,Math.min(50,timeLeft)));
},[flash,mode]);
 useEffect(()=>{if(view==='arena')void loadMembership()},[view,loadMembership]);
 useEffect(()=>{if(!supabase||!userId||!joined||view!=='arena')return;let live=true;void supabase.rpc('arena_get_daily_status').then(({data,error})=>{if(!live||error)return;setDailyCompletion(data?.completed?{score:Number(data.score||0),total:Number(data.total||15)}:null)});return()=>{live=false}},[userId,joined,view]);
 const recoveryStarted=useRef(false);
 useEffect(()=>{
  if(view!=='arena'||!supabase||!userId||!joined||recoveryStarted.current)return;
  recoveryStarted.current=true;
  let live=true;
  void (async()=>{
   const {error:missError}=await supabase!.rpc('arena_sync_daily_miss');
   if(missError&&live)flash(missError.message);
   const {data,error}=await supabase!.rpc('arena_resume_active_session');
   if(!live)return;
   if(error){flash(error.message);return}
   if(!data?.found)return;
   // The recovery RPC returns only this participant's authorised session payload.
   // Do not query protected owner_id/session_type/invite_code columns directly.
   const ids=Array.isArray(data.question_ids)?data.question_ids as string[]:[];
   const restored:Session={
    id:String(data.session_id),status:String(data.status),track:data.track as Track,
    question_count:Number(data.question_count),current_index:Number(data.current_index||0),
    started_at:null,invite_code:data.invite_code||null
   };
   setMode(data.session_type==='friend'?'friends':'daily');
   setSession(restored);
   setQuestionIds(ids);
   setIsInviteOwner(!!data.is_owner);
   if(data.invite_code){setInviteCode(data.invite_code);const url=new URL(window.location.href);url.searchParams.set('arena_invite',data.invite_code);url.hash='arena';setInviteUrl(url.toString())}
   if(data.result_only){setResult({score:Number(data.score||0),total:Number(data.question_count||restored.question_count),status:data.status==='forfeited'?'forfeited':'completed'});setSession(null);setQuestion(null);return}
   if(data.status==='waiting'){setQuestion(null);return}
   if(data.session_type==='friend'&&data.status==='in_progress'){
    await loadQuestion(restored,ids,Number(data.current_index||0),Number(data.remaining_seconds||50));
    return;
   }
   if(data.status==='in_progress'&&data.question_id){await loadQuestion(restored,ids,Number(data.current_index||0),Number(data.remaining_seconds||50));}
  })();
  return()=>{live=false};
 },[view,joined,userId,loadQuestion,flash]);
 const finish=useCallback(async()=>{if(!supabase||!session)return;const {data,error}=await supabase.rpc('arena_finish_session',{p_session_id:session.id});if(error){flash(error.message);return}const finalScore=Number(data?.score||0);const finalTotal=Number(data?.total||session.question_count);setResult({score:finalScore,total:finalTotal,status:data?.status||'completed'});setDailyCompletion({score:finalScore,total:finalTotal});setQuestion(null);setSession(null);setQuestionIds([]);void loadBoard()},[session,flash,loadBoard]);
 const submitAnswer=useCallback(async(value:string|null,timeout=false)=>{
  if(!supabase||!session||!question||answer!==null)return;
  setAnswer(value||'__timeout__');
  const rpc=mode==='friends'?'arena_friend_submit_answer':'arena_submit_answer';
  const {data,error}=await supabase.rpc(rpc,{p_session_id:session.id,p_question_id:question.id,p_answer:value,p_timed_out:timeout});
  if(error){flash(error.message);setAnswer(null);return}
  if(mode==='friends'){
   const next=Number(data?.next_index??session.current_index);
   if(data?.status==='completed'||data?.settled){setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();setResult({score:Number(data?.score??0),total:session.question_count,status:'completed'});void loadBoard();return}
   if(data?.round_complete){setSession({...session,current_index:next});await loadQuestion(session,questionIds,next)}
   return;
  }
  const next=Number(data?.next_index??session.current_index+1);
  if(next>=session.question_count){await finish();return}
  setSession({...session,current_index:next});await loadQuestion(session,questionIds,next)
 },[mode,session,question,answer,questionIds,finish,loadQuestion,flash]);
 useEffect(()=>{if(!session||!question||answer!==null||result)return;const timer=window.setInterval(()=>setSeconds(s=>{if(s<=1){window.clearInterval(timer);void submitAnswer(null,true);return 0}return s-1}),1000);return()=>window.clearInterval(timer)},[session?.id,question?.id,answer,result,submitAnswer]);
 const startDaily=async()=>{if(!supabase)return;setDailyCompletion(null);setBusy(true);const {data,error}=await supabase.rpc('arena_start_daily');setBusy(false);if(error){flash(error.message);return}const s=data.session as Session;const ids=data.question_ids as string[];setSession(s);setQuestionIds(ids);setResult(null);await loadQuestion(s,ids,0)};
 const createInvite=async()=>{if(!supabase)return;setBusy(true);const {data,error}=await supabase.rpc('arena_create_friend_challenge',{p_question_count:questionCount});setBusy(false);if(error){flash(error.message);return}setMode('friends');setIsInviteOwner(true);setSession({id:data.session_id,status:'waiting',track,question_count:questionCount,current_index:0,started_at:null,invite_code:data.invite_code});setInviteCode(data.invite_code);const url=new URL(window.location.href);url.searchParams.set('arena_invite',data.invite_code);url.hash='arena';setInviteUrl(url.toString());};
 const acceptInvite=async()=>{if(!supabase||!friendCodeInput.trim())return;setBusy(true);const {data,error}=await supabase.rpc('arena_accept_friend_challenge',{p_invite_code:friendCodeInput.trim().toUpperCase()});setBusy(false);if(error){flash(error.message);return}setMode('friends');setIsInviteOwner(false);setSession(data.session as Session);setOpponentReady(!!data.opponent_ready);flash(data.opponent_ready?'Both players are ready. The match is starting.':'Accepted. Waiting for the challenge owner to become ready.');};
 const readyFriend=async()=>{if(!supabase||!session)return;const {error:stakeError}=await supabase.rpc('arena_friend_hold_stake',{p_session_id:session.id});if(stakeError){flash(stakeError.message);return}const {data,error}=await supabase.rpc('arena_friend_ready',{p_session_id:session.id});if(error){flash(error.message);return}setOpponentReady(!!data.both_ready);if(data.both_ready&&isInviteOwner){const {data:started,error:startError}=await supabase.rpc('arena_friend_start',{p_session_id:session.id});if(startError){flash(startError.message);return}const ids=started.question_ids as string[];setQuestionIds(ids);setSession(started.session as Session);await loadQuestion(started.session as Session,ids,0)}else flash('Ready confirmed. Waiting for your friend. No timer has started.')};
 useEffect(()=>{
  if(!session||session.status!=='waiting'||!supabase)return;
  const sessionId=session.id;
  let active=true;
  let checking=false;
  const check=async()=>{
   if(!active||checking||invalidatedSessions.current.has(sessionId))return;
   checking=true;
   const {data}=await supabase!.rpc('arena_friend_status',{p_session_id:sessionId});
   if(!active||invalidatedSessions.current.has(sessionId)){checking=false;return}
   if(data?.status==='forfeited'){
    setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();
    flash(data?.opponent_forfeited?'Your friend forfeited. Held stakes have been settled.':'The waiting challenge expired or you forfeited. Held stakes have been settled.');
    checking=false;return;
   }
   if(!isInviteOwner){
    const {data:match}=await supabase!.from('arena_sessions').select('status,question_ids,track,question_count').eq('id',sessionId).maybeSingle();
    if(!active||invalidatedSessions.current.has(sessionId)){checking=false;return}
    if(match?.status==='in_progress'&&Array.isArray(match.question_ids)&&match.question_ids.length){
     const ids=match.question_ids as string[];
     const s={...session,status:'in_progress',current_index:0};
     setQuestionIds(ids);setSession(s);await loadQuestion(s,ids,0);checking=false;return;
    }
   }
   if(data?.both_ready){
    setOpponentReady(true);
    if(data.status==='waiting'&&isInviteOwner){
     const {data:started}=await supabase!.rpc('arena_friend_start',{p_session_id:sessionId});
     if(!active||invalidatedSessions.current.has(sessionId)){checking=false;return}
     if(started?.question_ids){
      const ids=started.question_ids as string[];const s=started.session as Session;
      setQuestionIds(ids);setSession(s);await loadQuestion(s,ids,0);
     }
    }
   }
   checking=false;
  };
  const timer=window.setInterval(()=>{void check()},2000);
  void check();
  return()=>{active=false;window.clearInterval(timer)};
 },[session?.id,session?.status,loadQuestion,isInviteOwner,flash]);
 useEffect(()=>{if(!session||!['waiting','in_progress'].includes(session.status)||!supabase||mode!=='friends')return;const ping=()=>{void supabase!.rpc('arena_friend_heartbeat',{p_session_id:session.id})};ping();const timer=window.setInterval(ping,5000);return()=>window.clearInterval(timer)},[session?.id,session?.status,mode]);
 useEffect(()=>{
  if(!session||session.status!=='in_progress'||mode!=='friends'||!supabase)return;
  let active=true;
  let busy=false;
  const check=async()=>{
   if(busy)return;
   busy=true;
   const {data:status,error:statusError}=await supabase!.rpc('arena_friend_status',{p_session_id:session.id});
   if(!active){busy=false;return}
   if(!statusError&&status?.opponent_forfeited){setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();setResult({score:0,total:session.question_count,status:'opponent_forfeited'});flash('Your opponent forfeited the challenge. You win.');busy=false;return}
   const {data,error}=await supabase!.rpc('arena_friend_round_state',{p_session_id:session.id});
   if(!active){busy=false;return}
   if(error){busy=false;return}
   if(data?.status==='forfeited'){
    setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();
    setResult({score:0,total:session.question_count,status:'forfeited'});
    flash('The match ended by forfeiture. Your stake settlement has been processed.');
   }else if(data?.status==='completed'){
    setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();
    setResult({score:Number(data?.score??0),total:session.question_count,status:'completed'});
   }else{
    const nextIndex=Number(data?.index??session.current_index);
    const nextId=String(data?.question_id??'');
    if(nextId&&nextIndex!==session.current_index&&question?.id!==nextId){
     await loadQuestion(session,questionIds,nextIndex,Number(data?.remaining_seconds??50));
    }else if(data?.already_answered&&answer===null){setAnswer(data?.my_timed_out?'__timeout__':(data?.my_answer||'__answered__'))}
   }
   busy=false;
  };
  const timer=window.setInterval(()=>{void check()},2000);
  void check();
  return()=>{active=false;window.clearInterval(timer)};
},[session?.id,session?.status,session?.question_count,session?.current_index,mode,question?.id,questionIds,answer,loadQuestion,flash]);
 const cancelFriend=async()=>{if(!supabase||!session)return;const sessionId=session.id;invalidatedSessions.current.add(sessionId);const {data,error}=await supabase.rpc('arena_friend_forfeit',{p_session_id:sessionId});if(error){invalidatedSessions.current.delete(sessionId);flash(error.message);return}if(data?.settled!==true){invalidatedSessions.current.delete(sessionId);flash('Challenge settlement was not confirmed. Please refresh and check its status.');return}setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();if(data?.already_settled){flash('This challenge was already settled.');}else if(data?.winner_user_id){flash('You forfeited the match. Your friend wins and the stake settlement has been processed.')}else{flash('Challenge cancelled before the match began. Any held stakes have been refunded.')}void loadBoard()};
 const cancelAbandoned=async()=>{if(!supabase||!session)return;const sessionId=session.id;invalidatedSessions.current.add(sessionId);const {data,error}=await supabase.rpc('arena_friend_cancel_abandoned',{p_session_id:sessionId});if(error){invalidatedSessions.current.delete(sessionId);flash(error.message);return}setSession(null);setQuestion(null);setQuestionIds([]);clearInviteState();flash(data?.status==='forfeited'?'Abandoned challenge cancelled and held stakes refunded.':'Challenge cancellation completed.');};
 const clearInviteState=()=>{
  setInviteUrl('');setInviteCode('');setFriendCodeInput('');
  const url=new URL(window.location.href);url.searchParams.delete('arena_invite');
  if(url.hash==='#arena')url.hash='';
  window.history.replaceState({},'',url.toString());
 };
 const copyInvite=async()=>{try{await navigator.clipboard.writeText(inviteUrl);flash('Challenge link copied.')}catch{flash(inviteUrl)}};
 const copyInviteCode=async()=>{if(!inviteCode)return;try{await navigator.clipboard.writeText(inviteCode);flash('Challenge code copied.')}catch{flash(inviteCode)}};
 const deadline=new Date(now);const hour=Number(new Intl.DateTimeFormat('en-GB',{timeZone:'Africa/Lagos',hour:'2-digit',hourCycle:'h23'}).format(deadline));
 const challengeOpen=hour>=18&&hour<21;
 const selectedTrack=useMemo(()=>trackLabel[track],[track]);
 const podium=[leaderboard[1],leaderboard[0],leaderboard[2]];
 if(view==='leaderboard')return <section className="arena-shell arena-leaderboard-page" aria-label="FixIt Arena leaderboard">
  <div className="arena-board arena-board-featured"><div className="arena-board-heading"><div><span className="eyebrow">FIXIT KNOWLEDGE ARENA</span><h3>Arena leaderboard</h3><p>Top 25 players eligible to share the Arena reward pool.</p></div><div><button className={scope==='national'?'active':''} onClick={()=>setScope('national')}>National</button><button className={scope==='state'?'active':''} onClick={()=>setScope('state')}>State</button><button onClick={()=>void loadBoard()} aria-label="Refresh Arena leaderboard"><RefreshCw size={15}/></button></div></div>
   {leaderboard.length>0&&<div className="arena-podium" aria-label="Arena top three podium"><img className="arena-podium-bg" src="/assets/leaderboard-champions/leaderboard-podium-bg.png" alt=""/><img className="arena-podium-title" src="/assets/leaderboard-champions/leaderboard-champions-header.png" alt="Arena champions"/><div className="arena-podium-cards">{podium.map((row:any)=>row&&<article key={row.position} className={`arena-podium-card arena-podium-${row.position}`}><img src={row.position===1?'/assets/leaderboard-champions/champion-card.png':row.position===2?'/assets/leaderboard-champions/runner-up-card.png':'/assets/leaderboard-champions/third-place-card.png'} alt=""/><div><b title={row.display_name||row.public_id}>{row.display_name||row.public_id}</b><strong>{Number(row.total_score||row.score||0).toLocaleString('en-NG')} <small>points</small></strong></div></article>)}</div></div>}
   {leaderboard.length>0?<div className="arena-ribbon-list" aria-label="Arena leaderboard positions 4 to 25">{leaderboard.filter((row:any)=>Number(row.position)>3&&Number(row.position)<=25).map((row:any)=><div className={`arena-ribbon-row arena-ribbon-${((Number(row.position)-4)%8)+1}`} key={row.user_id||row.position}><b className="arena-ribbon-rank">{row.position}</b><span>{row.display_name||row.public_id}</span><strong>{Number(row.total_score||row.score||0).toLocaleString('en-NG')}</strong></div>)}</div>:<p className="arena-empty">No Arena scores have been recorded yet.</p>}
   <p className="arena-board-note">Only the top 25 appear here and share the Arena reward pool. Other players can see their individual positions under Personal Performance on the Arena page.</p>
  </div>
 </section>;
 return <section className="arena-shell" id="fixit-arena">
  <header className="arena-heading"><div className="arena-brand-icon"><Gamepad2 size={25}/></div><div><span className="eyebrow">THE FIXIT KNOWLEDGE ARENA</span><h2>Think fast. Rise higher.</h2><p>Daily knowledge battles and live friend challenges.</p></div></header>
  {!canPlay?<div className="arena-notice"><Medal size={22}/><div><b>{!userId?'Sign in to enter FixIt Arena':'Verify your locality to participate'}</b><p>Only registered, locality-verified FixIt members can join the Arena.</p></div></div>:!joined?<div className="arena-join"><h3>Choose your Arena track</h3><p>Your track determines the questions you receive. You can join only one track at a time.</p><div className="arena-track-grid">{(['art','science','hybrid'] as Track[]).map(t=><button key={t} className={`arena-track-card ${track===t?'selected':''}`} onClick={()=>setTrack(t)}><b>{trackLabel[t]}</b><span>{t==='art'?'Arts, humanities, history and current affairs':t==='science'?'Science, history and current affairs':'Arts, science, history and current affairs'}</span></button>)}</div><button className="btn btn-primary" disabled={busy} onClick={()=>void join()}>{busy?'Joining…':'Join FixIt Arena'}</button></div>:<>
   <div className="arena-member-strip"><span><Medal size={16}/> Joined · {selectedTrack}</span></div>
   <div className="arena-tabs"><button className={mode==='daily'?'active':''} onClick={()=>setMode('daily')}>Daily Challenge</button><button className={mode==='friends'?'active':''} onClick={()=>setMode('friends')}>Friend challenges</button></div>
   {session&&session.status==='waiting'?<div className="arena-waiting"><Users size={28}/><h3>Waiting for both players</h3><p>Questions and timers will not begin until both friends are present and ready.</p><button className="btn btn-primary" onClick={()=>void readyFriend()}>I’m ready</button>{inviteUrl&&<div className="arena-invite-link"><span>{inviteUrl}</span><button onClick={()=>void copyInvite()}><Copy size={15}/> Copy challenge link</button>{inviteCode&&<button onClick={()=>void copyInviteCode()}><Copy size={15}/> Copy challenge code</button>}</div>}<button className="btn btn-outline" onClick={()=>void cancelFriend()}>Cancel challenge</button><button className="btn btn-outline" onClick={()=>void cancelAbandoned()}>Cancel if opponent has been inactive for 5 minutes</button></div>:session&&question?<div className="arena-play"><div className="arena-play-top"><span>Question {session.current_index+1} of {session.question_count}</span><b className={seconds<=10?'urgent':''}><Clock3 size={15}/>{seconds}s</b></div><div className="arena-progress"><i style={{width:`${((session.current_index+1)/session.question_count)*100}%`}}/></div><span className="arena-category">{question.category} · {question.subcategory}</span><h3>{question.question_text}</h3><div className="arena-options">{letters.map(letter=><button key={letter} disabled={answer!==null} onClick={()=>void submitAnswer(letter)}><b>{letter}</b>{question.options?.[letter]}</button>)}</div><p className="arena-footnote">{mode==='friends'&&answer!==null?'Answer recorded. Waiting for your opponent to finish this round.':'Unanswered questions score zero and advance automatically after 50 seconds.'}</p>{mode==='friends'&&<button className="btn btn-outline" onClick={()=>void cancelFriend()}>Cancel and forfeit match</button>}</div>:result?<div className="arena-result"><Medal size={34}/><h3>{result.status==='opponent_forfeited'?'You win — opponent forfeited':result.status==='forfeited'?'Challenge forfeited':'Challenge complete'}</h3><strong>{result.score} / {result.total}</strong><p>{result.status==='opponent_forfeited'?'Your opponent disconnected or cancelled after the match began.':result.status==='forfeited'?'This match has ended by forfeiture.':'Your score has been recorded.'}</p><button className="btn btn-primary" onClick={()=>setResult(null)}>Finish</button></div>:mode==='daily'?(dailyCompletion?<div className="arena-daily arena-daily-completed"><div className="arena-live-label"><span/> TODAY'S DAILY CHALLENGE</div><h3>Today's Daily Challenge Completed ✓</h3><strong>{dailyCompletion.score} / {dailyCompletion.total}</strong><p>Your score has been recorded. Come back tomorrow for your next Daily Challenge.</p></div>:<div className="arena-daily"><div className="arena-live-label"><span/> DAILY CHALLENGE · 6:00 PM–9:00 PM WAT</div><h3>15 questions. 50 seconds each.</h3><p>Start any time during the daily window. Once started, you may finish all questions even if 9:00 PM passes.</p><button className="btn btn-primary" disabled={!challengeOpen||busy} onClick={()=>void startDaily()}><Play size={16}/>{busy?'Preparing…':challengeOpen?'Start today’s challenge':'Daily challenge is closed'}</button><small>{challengeOpen?'The challenge is open now.':'Come back between 6:00 PM and 9:00 PM WAT.'}</small></div>):<div className="arena-friends"><div className="arena-friend-create"><Swords size={25}/><h3>Challenge a friend</h3><p>Choose the length, share your private link, and wait. The match begins only when both players are ready.</p><label>Number of questions</label><div className="arena-count-options">{([15,25,50] as const).map(n=><button key={n} className={questionCount===n?'selected':''} onClick={()=>setQuestionCount(n)}>{n}</button>)}</div><button className="btn btn-primary" disabled={busy} onClick={()=>void createInvite()}>{busy?'Creating…':'Create challenge link'}</button>{inviteUrl&&<div className="arena-invite-link"><span>{inviteUrl}</span><button onClick={()=>void copyInvite()}><Copy size={15}/> Copy link</button>{inviteCode&&<button onClick={()=>void copyInviteCode()}><Copy size={15}/> Copy code</button>}</div>}</div><div className="arena-friend-accept"><Link2 size={24}/><h3>Accept a friend’s challenge</h3><p>Paste the challenge code shared by your friend.</p><input value={friendCodeInput} onChange={e=>setFriendCodeInput(e.target.value.toUpperCase())} placeholder="Challenge code"/><button className="btn btn-outline" disabled={busy||!friendCodeInput.trim()} onClick={()=>void acceptInvite()}>Accept challenge</button></div></div>}
   <div className="arena-personal-stats"><div className="arena-board-heading"><div><span className="eyebrow">YOUR ARENA RECORDS</span><h3>Personal performance</h3></div><button onClick={()=>void loadPersonalStats()} aria-label="Refresh personal statistics"><RefreshCw size={15}/></button></div><div className="arena-stat-grid">{personalStats.records.map((r:any)=><div className="arena-stat-card" key={r.record_type}><span>{String(r.record_type).toUpperCase()} BEST</span><strong>{r.best_score}</strong><small>{r.period_start} – {r.period_end}</small></div>)}</div><div className="arena-period-list">{personalStats.periods.map((p:any)=><div key={`${p.period_type}-${p.period_start}`}><b>{p.period_type}</b><span>{p.total_score} points · {p.completed_days} days</span><small>{p.period_start} – {p.period_end}</small></div>)}</div><div className="arena-personal-ranks"><b>Your leaderboard positions</b><div>{personalRanks.national&&<span>National <strong>#{personalRanks.national.position}</strong></span>}{personalRanks.state&&<span>{state} <strong>#{personalRanks.state.position}</strong></span>}{!personalRanks.national&&!personalRanks.state&&<small>Your ranking will appear after your first qualifying Daily Challenge score.</small>}</div></div></div>
   <div className="arena-leave-footer"><span>Membership settings</span><button onClick={()=>void leave()}>Leave Arena</button></div>
  </>}
 </section>;
}
