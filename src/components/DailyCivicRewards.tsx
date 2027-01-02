import {useCallback,useEffect,useRef,useState,type CSSProperties} from 'react';
import {ArrowUpRight,CheckCircle2,Gift,Loader2} from 'lucide-react';
import {supabase} from '../lib/supabase';

type StreakSummary={current_streak:number;longest_streak:number;last_activity_date:string|null};
type DailyTask={key:string;title:string;description:string;completed:boolean;points_awarded:number};
type RewardProgress={
 local_date:string;
 timezone:string;
 main_streak_enabled:boolean;
 power_streak_enabled:boolean;
 daily_tasks_enabled:boolean;
 main_streak:StreakSummary;
 power_streak:StreakSummary;
 daily_tasks:{tasks:DailyTask[];completed_count:number;points_earned:number;maximum_points:number};
};

type Destination='home'|'explore'|'voting'|'profile'|'about'|'howitworks'|'completeguide'|'impact'|'leaderboard'|'privacy';
const asset=(name:string)=>`${import.meta.env.BASE_URL}assets/${name}`;
const taskAssets:Record<string,string>={
 referral_registration:'daily-tasks/refer-friend.png',
 support_or_challenge_report:'daily-tasks/report-vote.png',
 share_report:'daily-tasks/share-report.png',
 share_poll:'daily-tasks/share-poll.png',
 maintain_main_streak:'daily-tasks/main-streak.png',
 maintain_power_streak:'daily-tasks/power-streak.png',
 referred_user_locality_verification:'daily-tasks/verified-referral.png',
 visit_about_page:'daily-tasks/about.png',
 add_profile_image:'daily-tasks/profile-image.png',
 enable_push_notifications:'daily-tasks/push-notifications.png',
 open_explore:'daily-tasks/explore.png',
 enable_two_factor_auth:'daily-tasks/two-factor-auth.png',
 watch_video_guide:'daily-tasks/video-guide.png',
 visit_complete_guide:'daily-tasks/complete-guide.png',
 get_locality_verified:'daily-tasks/locality-verified.png',
 update_gender:'daily-tasks/update-gender.png',
 add_date_of_birth:'daily-tasks/date-of-birth.png',
 vote_in_poll:'daily-tasks/vote-poll.png',
 open_impact_tracker:'daily-tasks/explore.png',view_state_leaderboard:'daily-tasks/explore.png',read_verified_report:'daily-tasks/report-vote.png',read_report_status_history:'daily-tasks/report-vote.png',filter_explore_category:'daily-tasks/explore.png',read_poll_scope:'daily-tasks/share-poll.png',view_voted_poll_results:'daily-tasks/share-poll.png',ask_fix_question:'daily-tasks/video-guide.png',read_privacy_policy:'daily-tasks/complete-guide.png',read_evidence_upload_guide:'daily-tasks/complete-guide.png',review_points_activity:'daily-tasks/main-streak.png',civic_safety_quiz:'daily-tasks/video-guide.png',
 join_fixit_arena:'daily-tasks/join-fixit-arena.png',play_daily_challenge:'daily-tasks/play-daily-challenge.png',
 challenge_a_friend:'daily-tasks/challenge-a-friend.png',score_ten_daily:'daily-tasks/score-ten-in-daily.png',
 score_ten_friends:'daily-tasks/score-ten-in-friends.png',win_friends_challenge:'daily-tasks/win-friends-challenge.png',
 follow_fixit_facebook:'daily-tasks/follow-on-facebook.png',follow_fixit_x:'daily-tasks/follow-on-x.png',
 finish_daily_under_8m:'daily-tasks/finish-daily-under-8m.png'
};
const taskDestinations:Record<string,Destination>={
 referral_registration:'profile',
 support_or_challenge_report:'explore',
 share_report:'explore',
 share_poll:'voting',
 maintain_main_streak:'home',
 maintain_power_streak:'explore',
 referred_user_locality_verification:'profile',
 visit_about_page:'about',
 add_profile_image:'profile',
 enable_push_notifications:'profile',
 open_explore:'explore',
 enable_two_factor_auth:'profile',
 watch_video_guide:'howitworks',
 visit_complete_guide:'completeguide',
 get_locality_verified:'profile',
 update_gender:'profile',
 add_date_of_birth:'profile',
 vote_in_poll:'voting',open_impact_tracker:'impact',view_state_leaderboard:'leaderboard',read_verified_report:'explore',read_report_status_history:'explore',filter_explore_category:'explore',read_poll_scope:'voting',view_voted_poll_results:'voting',ask_fix_question:'home',read_privacy_policy:'privacy',read_evidence_upload_guide:'completeguide',review_points_activity:'profile',civic_safety_quiz:'home',join_fixit_arena:'leaderboard',play_daily_challenge:'leaderboard',
 challenge_a_friend:'leaderboard',score_ten_daily:'leaderboard',score_ten_friends:'leaderboard',
 win_friends_challenge:'leaderboard',finish_daily_under_8m:'leaderboard'
};
const taskActionLabels:Record<string,string>={
 referral_registration:'Open referrals',
 support_or_challenge_report:'View reports',
 share_report:'View reports',
 share_poll:'View polls',
 maintain_main_streak:'Claim daily points',
 maintain_power_streak:'Find an activity',
 referred_user_locality_verification:'Open referrals',
 visit_about_page:'Open About',
 add_profile_image:'Add profile image',
 enable_push_notifications:'Enable notifications',
 open_explore:'Explore community needs',
 enable_two_factor_auth:'Set up 2FA',
 watch_video_guide:'Watch a video guide',
 visit_complete_guide:'Open Complete Guide',
 get_locality_verified:'Verify locality',
 update_gender:'Update gender',
 add_date_of_birth:'Add date of birth',
 vote_in_poll:'Vote in a poll',open_impact_tracker:'Open Impact tracker',view_state_leaderboard:'View state leaderboard',read_verified_report:'Read a verified report',read_report_status_history:'Check report status history',filter_explore_category:'Filter Explore by category',read_poll_scope:'Read poll scope and closing date',view_voted_poll_results:'View results of a poll you voted in',ask_fix_question:'Ask Fix a question about FixIt',read_privacy_policy:'Read Privacy policy',read_evidence_upload_guide:'Read evidence-upload safety guide',review_points_activity:'Review recent points activity',civic_safety_quiz:'Take Civic Safety Quiz',join_fixit_arena:'Open FixIt Arena',
 play_daily_challenge:'Play Daily Challenge',challenge_a_friend:'Challenge a friend',
 score_ten_daily:'Play Daily Challenge',score_ten_friends:'Play Friends Challenge',
 win_friends_challenge:'Play Friends Challenge',follow_fixit_facebook:'Follow on Facebook',
 follow_fixit_x:'Follow on X',finish_daily_under_8m:'Play Daily Challenge'
};
const taskDescriptions:Record<string,string>={
 join_fixit_arena:'Join FixIt Arena to unlock its challenges.',play_daily_challenge:'Complete today’s Daily Challenge.',
 challenge_a_friend:'Start a Friends Challenge match. It does not need to finish.',
 score_ten_daily:'Score at least 10 points in your one Daily Challenge attempt.',
 score_ten_friends:'Score at least 10 points in a Friends Challenge. Multiple attempts count.',
 win_friends_challenge:'Win a Friends Challenge match.',
 follow_fixit_facebook:'Follow FixIt on Facebook, then confirm in the app after 10 seconds.',
 follow_fixit_x:'Follow FixIt on X, then confirm in the app after 10 seconds.',
 finish_daily_under_8m:'Complete the Daily Challenge in less than 8 minutes.',
 watch_video_guide:'Stay on the How it works page for at least 30 seconds. Video playback is not checked.'};
const taskTitles:Record<string,string>={
 join_fixit_arena:'Join FixIt Arena',play_daily_challenge:'Play Daily Challenge',challenge_a_friend:'Challenge a Friend',
 score_ten_daily:'Score 10+ in Daily',score_ten_friends:'Score 10+ in Friends',win_friends_challenge:'Win Friends Challenge',
 follow_fixit_facebook:'Follow FixIt on Facebook',follow_fixit_x:'Follow FixIt on X',finish_daily_under_8m:'Finish Daily Under 8m',
 watch_video_guide:'Watch video for 30 seconds',open_impact_tracker:'Open the Impact tracker',view_state_leaderboard:'View your state leaderboard',read_verified_report:'Read a verified report',read_report_status_history:'Check a report’s status history',filter_explore_category:'Filter Explore by category',read_poll_scope:'Read a poll’s scope and closing date',view_voted_poll_results:'View results for a poll you voted in',ask_fix_question:'Ask Fix a question about FixIt',read_privacy_policy:'Read the Privacy policy',read_evidence_upload_guide:'Read the evidence-upload safety chapter',review_points_activity:'Review recent points activity',civic_safety_quiz:'Complete the Civic Safety Quiz'};
const taskAccents=['#f59e0b','#f97316','#14b8a6','#8b5cf6','#22c55e','#a855f7','#0ea5e9','#3b82f6','#ec4899','#f59e0b','#06b6d4','#2563eb','#ef4444','#8b5cf6','#16a34a','#d946ef','#f97316','#0ea5e9'];

function nextMilestone(days:number){
 const milestones=[7,14,30,60,90,120,150,180,210,240,270,300,330,360,365];
 if(days<365)return milestones.find(value=>value>days)||365;
 return (Math.floor(days/30)+1)*30;
}
function milestoneReward(days:number){if(days===7)return 20;if(days===14)return 45;if(days===30)return 100;if(days===60)return 200;if(days===90)return 300;if(days===365)return 365;return days>=120&&days%30===0?100:0;}

function StreakCard({title,days,longest,enabled,kind}:{title:string;days:number;longest:number;enabled:boolean;kind:'main'|'power'}){
 const next=nextMilestone(days);
 const progress=days>=next?100:Math.min(100,Math.round((days/next)*100));
 return <article className={`dcr-streak-card ${kind}`}>
  <div className={`dcr-streak-icon ${kind}`}><img src={asset(`rewards/${kind==='main'?'main-streak-icon':'power-streak-icon'}.png`)} alt=""/></div>
  <div className="dcr-streak-copy">
   <div className="dcr-streak-title-row"><b>{title}</b><span>{enabled?'ACTIVE':'PAUSED'}</span></div>
   <div className="dcr-streak-number">{days.toLocaleString()} <small>{days===1?'day':'days'}</small></div>
   <p className="dcr-streak-description">{kind==='main'?'Claim the existing five daily points once per WAT day. Missing a WAT day resets it; no rollover or grace.':'Complete at least three qualifying Daily Civic Tasks each WAT day. Missing a WAT day resets the streak.'}</p>
   <div className="dcr-streak-meta">Longest: {longest.toLocaleString()} days · Next milestone: {enabled?`${next} days · +${milestoneReward(next)} points`:'paused'}</div>
   <div className="dcr-progress-track"><span style={{width:`${progress}%`}}/></div>
  </div>
  <img className={`dcr-streak-art ${kind}`} src={asset(`rewards/${kind==='main'?'streak-calendar':'power-rocket'}.png`)} alt=""/>
 </article>;
}

function CivicSafetyQuiz({onClose,onDone}:{onClose:()=>void;onDone:()=>void}){
 const [state,setState]=useState<any>(null),[busy,setBusy]=useState(false),[feedback,setFeedback]=useState<any>(null),[error,setError]=useState('');
 const start=async()=>{if(!supabase)return;setBusy(true);const {data,error}=await supabase.rpc('start_civic_safety_quiz');if(error)setError(error.message);else{setState(data);setFeedback(null);setError('')}setBusy(false)};
 const answer=async(index:number)=>{if(!supabase||!state?.attempt_id||feedback)return;setBusy(true);const {data,error}=await supabase.rpc('answer_civic_safety_quiz',{p_attempt_id:state.attempt_id,p_question_id:state.question.id,p_selected_option:index});if(error)setError(error.message);else setFeedback({...data,selected_option:index});setBusy(false)};
 const nextQuestion=()=>{if(!feedback?.next_question)return;setState((current:any)=>({...current,index:(current.index||0)+1,question:feedback.next_question}));setFeedback(null)};
 const showResult=()=>{if(feedback?.complete)setState((current:any)=>({...current,result:feedback}))};
 useEffect(()=>{void start()},[]);
 const passed=!!state?.result?.passed;
 return <div className="dcr-quiz-backdrop"><section className={`dcr-quiz ${state?.result?(passed?'dcr-quiz-result-pass':'dcr-quiz-result-try'):''}`} role="dialog" aria-modal="true" aria-label="Civic Safety Quiz">
  <button className="dcr-quiz-close" onClick={onClose}>Close</button><span className="eyebrow">FIXIT CIVIC SAFETY</span><h3>Civic Safety Quiz</h3>
  {error&&<p role="alert">{error}</p>}{busy&&!state&&<p>Preparing your questions…</p>}
  {state?.result?<div className="dcr-quiz-result-content">
   <div className="dcr-quiz-result-symbol" aria-hidden="true">{passed?'★':'✦'}</div>
   <span className="dcr-quiz-result-kicker">{passed?'GREAT WORK':'KEEP LEARNING'}</span>
   <h4>{passed?'You passed!':'You’re getting there!'}</h4>
   <p className="dcr-quiz-score">{state.result.score}<span>/3</span></p>
   <p>{passed?'Excellent work. You’ve completed the Civic Safety Quiz and your task completion has been recorded.':'Good effort. Every attempt is a chance to learn and improve. Review the explanations and give it another try.'}</p>
   {state.result.retry_available&&<button className="btn btn-primary dcr-quiz-retry" onClick={()=>{setState(null);setFeedback(null);setError('');void start()}}>Try again</button>}
   <button className="btn btn-outline" onClick={onDone}>Finish</button>
  </div>:state?.question?<>
   <small>Question {(state.index||0)+1} of 3 · Attempt {state.attempt_no}</small><h4>{state.question.question}</h4>
   <div className="dcr-quiz-options">{state.question.options.map((o:string,i:number)=>{
    const selected=feedback?.selected_option===i;
    const answerClass=selected?(feedback.correct?'is-selected-correct':'is-selected-wrong'):'';
    return <button key={i} className={answerClass} aria-pressed={selected} disabled={busy||!!feedback} onClick={()=>void answer(i)}>{o}{selected&&<span className="dcr-quiz-answer-mark" aria-hidden="true">{feedback.correct?'✓':'✕'}</span>}</button>;
   })}</div>
   {feedback&&<><p className={feedback.correct?'is-correct':'is-wrong'}>{feedback.correct?'Correct.':'Not quite.'} {feedback.explanation}</p>{feedback.complete?<button className="btn btn-primary dcr-quiz-next" disabled={busy} onClick={showResult}>See results</button>:<button className="btn btn-primary dcr-quiz-next" disabled={busy} onClick={nextQuestion}>Next question</button>}</>}
  </>:<p>{error||'Loading quiz…'}</p>}
 </section></div>
}

const socialPages: Record<string, string> = {
  follow_fixit_facebook: 'https://www.facebook.com/fixit9ja.org',
  follow_fixit_x: 'https://x.com/letsfixit9ja',
};

export function DailyCivicRewards({userId,onNavigate,flash,showTasks=true}:{userId:string|null;onNavigate:(tab:Destination)=>void;flash:(message:string)=>void;showTasks?:boolean}){
 const [progress,setProgress]=useState<RewardProgress|null>(null);
 const startSocialFollow=async(taskKey:string)=>{
  if(!supabase)return;
  const page=socialPages[taskKey];
  if(!page)return;
  const {error}=await supabase.rpc('record_daily_civic_task_proof',{
   p_task_key:taskKey,p_proof_ref:taskKey,p_details:{action:'opened'}
  });
  if(error){flashRef.current(error.message);return;}
  try{window.sessionStorage.setItem('fixit-social-follow-pending',taskKey);}catch{}
  window.location.assign(page);
 };

 const confirmSocialFollow=async(taskKey:string)=>{
  if(!supabase||!socialReady[taskKey])return;
  const {error}=await supabase.rpc('record_daily_civic_task_proof',{
   p_task_key:taskKey,p_proof_ref:taskKey,p_details:{action:'confirm'}
  });
  if(error){flashRef.current(error.message);return;}
  setSocialReady(v=>({...v,[taskKey]:false}));
  flashRef.current('Follow confirmation recorded.');
  await refresh();
 };

 const [loading,setLoading]=useState(false);
 const [quizOpen,setQuizOpen]=useState(false);
 const [socialReady,setSocialReady]=useState<Record<string,boolean>>({});
 const socialTimers=useRef<Record<string,number>>({});
 const socialResumeInFlight=useRef(false);
 const flashRef=useRef(flash);
 useEffect(()=>{flashRef.current=flash;},[flash]);

 const refresh=useCallback(async()=>{
  if(!supabase||!userId){setProgress(null);return;}
  setLoading(true);
  const {data,error}=await supabase.rpc('get_my_reward_progress');
  if(error){flashRef.current('Your reward progress could not be loaded. Please try again.');}
  else setProgress(data as RewardProgress);
  setLoading(false);
 },[userId]);

 const recordProof=useCallback(async(taskKey:string,proofRef:string,details:any={})=>{if(!supabase)return;const args={p_task_key:taskKey,p_proof_ref:proofRef,p_details:details};const first=await supabase.rpc('record_daily_civic_task_proof',args);if(first.error){flashRef.current(first.error.message);return}await new Promise(resolve=>window.setTimeout(resolve,10000));const second=await supabase.rpc('record_daily_civic_task_proof',args);if(second.error)flashRef.current(second.error.message);else{flashRef.current('Task progress recorded.');await refresh()}},[userId,refresh]);

 useEffect(()=>{
  let disposed=false;

  const resume=async()=>{
   if(!supabase||socialResumeInFlight.current)return;

   let taskKey='';
   try{
    taskKey=window.sessionStorage.getItem('fixit-social-follow-pending')||'';
   }catch{}

   if(taskKey!=='follow_fixit_facebook'&&taskKey!=='follow_fixit_x')return;
   if(socialTimers.current[taskKey]||socialReady[taskKey])return;

   socialResumeInFlight.current=true;
   try{
    const {error}=await supabase.rpc('record_daily_civic_task_proof',{
     p_task_key:taskKey,
     p_proof_ref:taskKey,
     p_details:{action:'opened'}
    });

    if(error){
     flashRef.current(error.message);
     return;
    }

    if(disposed||socialTimers.current[taskKey])return;

    socialTimers.current[taskKey]=window.setTimeout(()=>{
     if(!disposed){
      setSocialReady(v=>({...v,[taskKey]:true}));
      try{
       if(window.sessionStorage.getItem('fixit-social-follow-pending')===taskKey){
        window.sessionStorage.removeItem('fixit-social-follow-pending');
       }
      }catch{}
     }
     delete socialTimers.current[taskKey];
    },10000);
   }finally{
    socialResumeInFlight.current=false;
   }
  };

  const handlePageShow=()=>{void resume();};
  const handleVisibilityChange=()=>{
   if(document.visibilityState==='visible')void resume();
  };

  void resume();
  window.addEventListener('pageshow',handlePageShow);
  document.addEventListener('visibilitychange',handleVisibilityChange);

  return()=>{
   disposed=true;
   window.removeEventListener('pageshow',handlePageShow);
   document.removeEventListener('visibilitychange',handleVisibilityChange);
   Object.values(socialTimers.current).forEach(timer=>window.clearTimeout(timer));
   socialTimers.current={};
  };
 },[socialReady]);

 useEffect(()=>{void refresh();},[refresh]);
 useEffect(()=>{
  const handler=async(event:Event)=>{if(!supabase||!userId)return;const question=String((event as CustomEvent).detail?.question||'').trim();if(question.length<5)return;await recordProof('ask_fix_question','fix-assistant',{question});};
  window.addEventListener('fixit-fix-question-answered',handler);return()=>window.removeEventListener('fixit-fix-question-answered',handler);
 },[userId,refresh,recordProof]);
 useEffect(()=>{
  const handler=()=>{void refresh();};
  window.addEventListener('fixit-rewards-refresh',handler);
  return()=>window.removeEventListener('fixit-rewards-refresh',handler);
 },[refresh]);

 if(!userId)return null;

 return <section className="daily-civic-rewards" aria-label="Streaks and daily civic tasks">
  <div className="dcr-heading">
   <div><span className="eyebrow">YOUR DAILY IMPACT</span><h2>Consistency earns recognition.</h2><p>Main and Power Streaks are tracked separately. Daily Civic Tasks are shared by everyone and reset at midnight WAT.</p></div>
   <div className="dcr-heading-art"><img src={asset('rewards/achievement-trophy.png')} alt="Achievement trophy"/></div>
   <button className="dcr-refresh" type="button" onClick={()=>void refresh()} disabled={loading} aria-label="Refresh reward progress">{loading?<Loader2 size={17} className="dcr-spin"/>:<span aria-hidden="true">↻</span>}</button>
  </div>
  {loading&&!progress&&<div className="dcr-loading">Loading your reward progress…</div>}
  {progress&&<>
   <div className="dcr-streak-grid">
    <StreakCard title="Main Streak" days={progress.main_streak?.current_streak||0} longest={progress.main_streak?.longest_streak||0} enabled={progress.main_streak_enabled} kind="main"/>
    <StreakCard title="Power Streak" days={progress.power_streak?.current_streak||0} longest={progress.power_streak?.longest_streak||0} enabled={progress.power_streak_enabled} kind="power"/>
   </div>
   {quizOpen&&<CivicSafetyQuiz onClose={()=>setQuizOpen(false)} onDone={()=>{setQuizOpen(false);void refresh();}}/>}{showTasks&&<div className="dcr-task-panel">
    <div className="dcr-task-heading">
     <div><span className="eyebrow">TODAY · {progress.local_date}</span><h3>Daily Civic Tasks</h3><p>Complete the three tasks selected for today.</p></div>
     <div className="dcr-task-total"><b>{progress.daily_tasks?.completed_count||0}/3</b><small>completed</small></div>
    </div>
    {progress.daily_tasks_enabled?<>
     <div className="dcr-task-progress"><span style={{width:`${Math.min(100,((progress.daily_tasks?.completed_count||0)/3)*100)}%`}}/></div>
     <div className="dcr-task-grid">
      {(progress.daily_tasks?.tasks||[]).map((task,index)=><article className={`dcr-task-card task-${index+1} ${task.completed?'is-complete':''}`} key={task.key} style={{'--task-accent':taskAccents[index%taskAccents.length]} as CSSProperties}>
       <div className="dcr-task-icon"><img src={asset(taskAssets[task.key]||'rewards/daily-task-icon.png')} alt=""/></div>
       <div className="dcr-task-copy"><b>{taskTitles[task.key]||task.title}</b><p>{taskDescriptions[task.key]||task.description}</p><small>{task.completed?`Completed · +${task.points_awarded} points`:'Not completed yet'}</small>
        {!task.completed&&(task.key==='follow_fixit_facebook'||task.key==='follow_fixit_x')&&<div className="dcr-task-social">
                <button type="button" className="dcr-task-action" onClick={()=>void startSocialFollow(task.key)}>Open page <ArrowUpRight size={14}/></button>
                <button type="button" className="dcr-task-action" disabled={!socialReady[task.key]} onClick={()=>void confirmSocialFollow(task.key)}>I’ve followed FixIt</button>
              </div>}
        {!task.completed&&task.key==='civic_safety_quiz'&&<button type="button" className="dcr-task-action" onClick={()=>setQuizOpen(true)}>Start quiz <ArrowUpRight size={14}/></button>}
        {!task.completed&&taskDestinations[task.key]&&task.key!=='civic_safety_quiz'&&<button type="button" className="dcr-task-action" onClick={async()=>{if(['join_fixit_arena','play_daily_challenge','challenge_a_friend','score_ten_daily','score_ten_friends','win_friends_challenge','finish_daily_under_8m'].includes(task.key)){window.dispatchEvent(new Event('fixit-open-arena'));return;}if(task.key==='watch_video_guide'){try{window.sessionStorage.setItem('fixit-daily-guide-visit','1')}catch{}onNavigate('howitworks');return;}onNavigate(taskDestinations[task.key]);if(task.key==='ask_fix_question'){window.dispatchEvent(new Event('fixit-open-fix-assistant'));return;}if(!supabase)return;let ref=task.key,details:any={};if(task.key==='view_state_leaderboard')ref='state';if(task.key==='filter_explore_category')window.dispatchEvent(new Event('fixit-filter-explore-category'));if(task.key==='read_verified_report'){const {data}=await supabase.from('needs').select('id').in('status',['verified','verified_qualified']).limit(1).maybeSingle();if(!data){ref='fallback:verified-report-guide';onNavigate('completeguide')}else{ref=data.id;window.dispatchEvent(new CustomEvent('fixit-open-report-detail',{detail:{reportId:data.id}}))}}else if(task.key==='read_report_status_history'){const {data}=await supabase.from('needs').select('id').limit(1).maybeSingle();if(!data){ref='fallback:report-status-guide';onNavigate('completeguide')}else{ref=data.id;window.dispatchEvent(new CustomEvent('fixit-open-report-detail',{detail:{reportId:data.id}}))}}else if(task.key==='read_poll_scope'){const {data}=await supabase.from('voting_polls').select('id').eq('status','published').limit(1).maybeSingle();if(!data){ref='fallback:poll-scope-guide';onNavigate('completeguide')}else ref=data.id}else if(task.key==='view_voted_poll_results'){ref='';}else if(task.key==='filter_explore_category'){ref='Education'}await recordProof(task.key,ref,details);}}>{taskActionLabels[task.key]||'Open'} <ArrowUpRight size={14}/></button>}
       </div>
       <div className="dcr-task-check">{task.completed?<img src={asset('rewards/task-complete-icon.png')} alt="Completed"/>:<span aria-label="Not completed"/>}</div>
      </article>)}
     </div>
     <div className="dcr-task-footer"><span><Gift size={17}/> Earn 1, 2 and 3 points as you complete each task.</span><b>{progress.daily_tasks?.points_earned||0}/6 points</b></div>
     <img className="dcr-task-wave" src={asset('rewards/reward-wave-accent.png')} alt=""/>
    </>:<p className="dcr-paused">Daily Civic Tasks are temporarily paused by FixIt administrators.</p>}
   </div>}
  </>}
 </section>;
}
