import {useCallback,useEffect,useRef,useState} from 'react';
import {Activity,ArrowUpRight,CheckCircle2,Flame,Gift,Loader2,Target} from 'lucide-react';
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

type Destination='explore'|'voting'|'profile';
const taskDestinations:Record<string,Destination>={
 referral_registration:'profile',
 support_or_challenge_report:'explore',
 share_report:'explore',
 share_poll:'voting',
 maintain_power_streak:'explore',
 referred_user_locality_verification:'profile'
};
const taskActionLabels:Record<string,string>={
 referral_registration:'Open referrals',
 support_or_challenge_report:'View reports',
 share_report:'View reports',
 share_poll:'View polls',
 maintain_power_streak:'Find an activity',
 referred_user_locality_verification:'Open referrals'
};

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
  <div className="dcr-streak-icon">{kind==='main'?<Flame size={18}/>:<Activity size={18}/>}</div>
  <div className="dcr-streak-copy">
   <div className="dcr-streak-title-row"><b>{title}</b><span>{enabled?'ACTIVE':'PAUSED'}</span></div>
   <div className="dcr-streak-number">{days.toLocaleString()} <small>{days===1?'day':'days'}</small></div>
   <p className="dcr-streak-description">{kind==='main'?'Claim the existing five daily points once per WAT day. Missing a WAT day resets it; no rollover or grace.':'Complete at least one qualifying civic action each WAT day. Multiple actions count as one day; missing a WAT day resets it.'}</p>
   <div className="dcr-streak-meta">Longest: {longest.toLocaleString()} days · Next milestone: {enabled?`${next} days · +${milestoneReward(next)} points`:'paused'}</div>
   <div className="dcr-progress-track"><span style={{width:`${progress}%`}}/></div>
  </div>
 </article>;
}

export function DailyCivicRewards({userId,onNavigate,flash}:{userId:string|null;onNavigate:(tab:Destination)=>void;flash:(message:string)=>void}){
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
   <button className="dcr-refresh" type="button" onClick={()=>void refresh()} disabled={loading} aria-label="Refresh reward progress">{loading?<Loader2 size={17} className="dcr-spin"/>:<Activity size={17}/>}</button>
  </div>
  {loading&&!progress&&<div className="dcr-loading">Loading your reward progress…</div>}
  {progress&&<>
   <div className="dcr-streak-grid">
    <StreakCard title="Main Streak" days={progress.main_streak?.current_streak||0} longest={progress.main_streak?.longest_streak||0} enabled={progress.main_streak_enabled} kind="main"/>
    <StreakCard title="Power Streak" days={progress.power_streak?.current_streak||0} longest={progress.power_streak?.longest_streak||0} enabled={progress.power_streak_enabled} kind="power"/>
   </div>
   <div className="dcr-task-panel">
    <div className="dcr-task-heading">
     <div><span className="eyebrow">TODAY · {progress.local_date}</span><h3>Daily Civic Tasks</h3><p>Complete the three tasks selected for today.</p></div>
     <div className="dcr-task-total"><b>{progress.daily_tasks?.completed_count||0}/3</b><small>completed</small></div>
    </div>
    {progress.daily_tasks_enabled?<>
     <div className="dcr-task-progress"><span style={{width:`${Math.min(100,((progress.daily_tasks?.completed_count||0)/3)*100)}%`}}/></div>
     <div className="dcr-task-grid">
      {(progress.daily_tasks?.tasks||[]).map(task=><article className={`dcr-task-card ${task.completed?'is-complete':''}`} key={task.key}>
       <div className="dcr-task-status">{task.completed?<CheckCircle2 size={18}/>:<Target size={18}/>}</div>
       <div className="dcr-task-copy"><b>{task.title}</b><p>{task.description}</p><small>{task.completed?`Completed · +${task.points_awarded} points`:'Not completed yet'}</small></div>
       {taskDestinations[task.key]&&<button type="button" className="dcr-task-action" disabled={task.completed} onClick={()=>onNavigate(taskDestinations[task.key])}>{taskActionLabels[task.key]} <ArrowUpRight size={13}/></button>}
      </article>)}
     </div>
     <div className="dcr-task-footer"><span><Gift size={15}/> Earn 1, 2 and 3 points as you complete each task.</span><b>{progress.daily_tasks?.points_earned||0}/6 points</b></div>
    </>:<p className="dcr-paused">Daily Civic Tasks are temporarily paused by FixIt administrators.</p>}
   </div>
  </>}
 </section>;
}
