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

type Destination='home'|'explore'|'voting'|'profile'|'about'|'howitworks'|'completeguide';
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
 vote_in_poll:'daily-tasks/vote-poll.png'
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
 vote_in_poll:'voting'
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
 vote_in_poll:'Vote in a poll'
};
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
   <p className="dcr-streak-description">{kind==='main'?'Claim the existing five daily points once per WAT day. Missing a WAT day resets it; no rollover or grace.':'Complete at least one qualifying civic action each WAT day. Multiple actions count as one day; missing a WAT day resets it.'}</p>
   <div className="dcr-streak-meta">Longest: {longest.toLocaleString()} days · Next milestone: {enabled?`${next} days · +${milestoneReward(next)} points`:'paused'}</div>
   <div className="dcr-progress-track"><span style={{width:`${progress}%`}}/></div>
  </div>
  <img className={`dcr-streak-art ${kind}`} src={asset(`rewards/${kind==='main'?'streak-calendar':'power-rocket'}.png`)} alt=""/>
 </article>;
}

export function DailyCivicRewards({userId,onNavigate,flash,showTasks=true}:{userId:string|null;onNavigate:(tab:Destination)=>void;flash:(message:string)=>void;showTasks?:boolean}){
 const [progress,setProgress]=useState<RewardProgress|null>(null);
 const [loading,setLoading]=useState(false);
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

 useEffect(()=>{void refresh();},[refresh]);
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
   {showTasks&&<div className="dcr-task-panel">
    <div className="dcr-task-heading">
     <div><span className="eyebrow">TODAY · {progress.local_date}</span><h3>Daily Civic Tasks</h3><p>Complete the three tasks selected for today.</p></div>
     <div className="dcr-task-total"><b>{progress.daily_tasks?.completed_count||0}/3</b><small>completed</small></div>
    </div>
    {progress.daily_tasks_enabled?<>
     <div className="dcr-task-progress"><span style={{width:`${Math.min(100,((progress.daily_tasks?.completed_count||0)/3)*100)}%`}}/></div>
     <div className="dcr-task-grid">
      {(progress.daily_tasks?.tasks||[]).map((task,index)=><article className={`dcr-task-card task-${index+1} ${task.completed?'is-complete':''}`} key={task.key} style={{'--task-accent':taskAccents[index%taskAccents.length]} as CSSProperties}>
       <div className="dcr-task-icon"><img src={asset(taskAssets[task.key]||'rewards/daily-task-icon.png')} alt=""/></div>
       <div className="dcr-task-copy"><b>{task.title}</b><p>{task.description}</p><small>{task.completed?`Completed · +${task.points_awarded} points`:'Not completed yet'}</small>
        {!task.completed&&taskDestinations[task.key]&&<button type="button" className="dcr-task-action" onClick={()=>onNavigate(taskDestinations[task.key])}>{taskActionLabels[task.key]||'Open'} <ArrowUpRight size={14}/></button>}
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
