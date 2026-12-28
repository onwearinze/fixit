import {useCallback,useEffect,useState} from 'react';
import {Award,CalendarDays,Flame,RefreshCw,Star,Trophy,UserRound,Users,Zap} from 'lucide-react';
import {supabase} from '../lib/supabase';
import './leaderboard-champions.css';

type Scope='national'|'state';
type Entry={position:number;label:string;is_me:boolean;qualifying_points:number;best_main_streak:number;best_power_streak:number;power_activity_days:number;combined_score:number};
type Board={scope:Scope;scope_key:string;leaderboard_date:string|null;top:Entry[];me:Entry|null};
const number=(n:number)=>Number(n||0).toLocaleString('en-NG');
const dateLabel=(value:string|null)=>value?new Date(`${value}T12:00:00+01:00`).toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric'}):'Awaiting first snapshot';

const podiumAssets={
 first:'/assets/leaderboard-champions/champion-card.png',
 second:'/assets/leaderboard-champions/runner-up-card.png',
 third:'/assets/leaderboard-champions/third-place-card.png'
} as const;

export function Leaderboards({state,verified}:{state:string;verified:boolean}){
 const [scope,setScope]=useState<Scope>('national');
 const [board,setBoard]=useState<Board|null>(null);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const load=useCallback(async()=>{
  if(!supabase||!verified)return;
  setBusy(true);setError('');
  const {data,error}=await supabase.rpc('get_fixit_leaderboard',{p_scope:scope,p_state:scope==='state'?state:null});
  if(error){setError(error.message);setBoard(null)}else setBoard(data as Board);
  setBusy(false);
 },[scope,state,verified]);
 useEffect(()=>{void load()},[load]);
 const rows=board?.top||[];
 const podium=[rows[1],rows[0],rows[2]];
 const me=board?.me||rows.find(row=>row.is_me)||null;
 const highest=(key:'best_main_streak'|'best_power_streak'|'power_activity_days'|'qualifying_points')=>rows.reduce((value,row)=>Math.max(value,row[key]||0),0);
 const cardPosition=(position:number)=>position===1?'first':position===2?'second':'third';
 return <section className="leaderboard-page">
  <div className="leaderboard-intro"><div className="leaderboard-emblem"><Trophy size={30}/></div><div><span className="eyebrow">FIXIT COMMUNITY HONOURS</span><h2>National &amp; State Civic Champions</h2><p>Honouring verified members driving positive change across Nigeria.</p></div></div>
  {!verified?<div className="leaderboard-empty"><Award size={28}/><h3>Verify your locality to join</h3><p>Leaderboards are limited to locality-verified members. Complete verification from My profile to participate.</p></div>:<>
   <div className="leaderboard-controls"><div className="leaderboard-switch" role="tablist" aria-label="Leaderboard scope"><button role="tab" aria-selected={scope==='national'} className={scope==='national'?'active':''} onClick={()=>setScope('national')}>🇳🇬 National</button><button role="tab" aria-selected={scope==='state'} className={scope==='state'?'active':''} onClick={()=>setScope('state')}>⌖ {state||'My state'}</button><button className="leaderboard-refresh" onClick={()=>void load()} disabled={busy} aria-label="Refresh leaderboard"><RefreshCw size={16}/></button></div></div>
   <div className="leaderboard-meta"><span>{board?.scope_key|| (scope==='national'?'Nigeria':state)} leaderboard</span><span>Daily snapshot · {dateLabel(board?.leaderboard_date||null)}</span></div>
   {busy?<div className="leaderboard-empty">Loading verified rankings…</div>:error?<div className="leaderboard-empty"><p>{error}</p><button className="btn btn-outline btn-small" onClick={()=>void load()}>Try again</button></div>:<>
    {rows.length>=3&&<div className="champions-stage" aria-label="The Civic Champions top three">
      <img className="champions-stage-bg" src="/assets/leaderboard-champions/leaderboard-podium-bg.png" alt="" aria-hidden="true"/>
      <img className="champions-stage-header" src="/assets/leaderboard-champions/leaderboard-champions-header.png" alt="The Civic Champions" />
      <div className="champions-stage-cards">
       {podium.map(row=>row&&<article key={row.position} className={`champions-card champions-card-${cardPosition(row.position)}`}>
        <img className="champions-card-art" src={podiumAssets[cardPosition(row.position)]} alt="" aria-hidden="true"/>
        <div className="champions-card-live">
         <span className="champions-card-avatar"><UserRound aria-hidden="true"/></span>
         <b className="champions-card-name" title={row.label}>{row.label}</b>
         <span className="champions-card-points">{number(row.qualifying_points)} <small>points</small></span>
        </div>
       </article>)}
      </div>
     </div>}
    <div className="leaderboard-stat-strip">
     <div className="leaderboard-stat"><Users/><b>{number(rows.length)}</b><span>Members</span></div>
     <div className="leaderboard-stat"><Flame/><b>{number(highest('best_main_streak'))}d</b><span>Main best</span></div>
     <div className="leaderboard-stat"><Zap/><b>{number(highest('best_power_streak'))}d</b><span>Power best</span></div>
     <div className="leaderboard-stat"><CalendarDays/><b>{number(highest('power_activity_days'))}</b><span>Power days</span></div>
     <div className="leaderboard-stat"><Star/><b>{number(highest('qualifying_points'))}</b><span>Top points</span></div>
    </div>
    <div className="leaderboard-table-wrap"><div className="leaderboard-table-heading"><div><h3>Top 100 Citizens</h3><p>Four equally weighted rankings · lower combined score wins</p></div><span>{rows.length} members</span></div>
     <div className="leaderboard-table-scroll"><table className="leaderboard-table"><thead><tr><th>Rank</th><th>Member</th><th>Points</th><th>Main best</th><th>Power best</th><th>Power days</th><th>Score</th></tr></thead><tbody>{rows.map(row=><tr key={row.position} className={`${row.is_me?'is-me':''} ${row.position<=3?'top-three':''}`}><td><b className="leaderboard-rank">{row.position<=3?<span className={`rank-medal rank-${row.position}`}>{row.position}</span>:row.position}</b></td><td><span className="leaderboard-member">{row.label}{row.is_me&&<small>You</small>}</span></td><td>{number(row.qualifying_points)}</td><td><span className="metric-inline"><Flame size={13}/>{number(row.best_main_streak)}d</span></td><td><span className="metric-inline"><Zap size={13}/>{number(row.best_power_streak)}d</span></td><td><span className="metric-inline"><CalendarDays size={13}/>{number(row.power_activity_days)}</span></td><td><b>{number(row.combined_score)}</b></td></tr>)}</tbody></table></div>
     <div className="leaderboard-mobile-list">{rows.map(row=><div key={row.position} className={`leaderboard-mobile-row ${row.is_me?'is-me':''}`}><span className={`rank-medal rank-${row.position<=3?row.position:0}`}>{row.position}</span><div className="mobile-member-name"><b>{row.label}</b>{row.is_me&&<small>You</small>}<span>{number(row.qualifying_points)} points · Score {number(row.combined_score)}</span></div><div className="mobile-member-metrics"><span><Flame size={12}/>{number(row.best_main_streak)}d</span><span><Zap size={12}/>{number(row.best_power_streak)}d</span><span><CalendarDays size={12}/>{number(row.power_activity_days)}</span></div></div>)}</div>
    </div>
    {me&&<div className="leaderboard-my-position"><div className="my-position-avatar"><UserRound size={28}/></div><div className="my-position-copy"><span className="eyebrow">YOUR {scope==='national'?'NATIONAL':'STATE'} POSITION</span><b>#{number(me.position)} · {me.label}</b><small>{me.position<=100?'You are on the Top 100 leaderboard.':'Your position is shown separately because it is outside the Top 100.'}</small></div><div className="my-position-metrics"><span><b>{number(me.qualifying_points)}</b><small>Points</small></span><span><b>{number(me.best_main_streak)}d</b><small>Main best</small></span><span><b>{number(me.best_power_streak)}d</b><small>Power best</small></span><span><b>{number(me.power_activity_days)}</b><small>Power days</small></span></div></div>}
    {!rows.length&&<div className="leaderboard-empty"><Trophy size={28}/><h3>No rankings yet</h3><p>The first daily snapshot will appear after the scheduled leaderboard run.</p></div>}
   </>}
   <div className="leaderboard-rules"><b>How ranking works</b><p>Four measures count equally: qualifying points, your best Main Streak, your best Power Streak and the number of distinct days with qualifying Power activity. FixIt ranks members separately on each measure, then adds those four rank positions. The lowest combined score wins. This is why someone with fewer points can rank first: stronger positions across the other measures can produce a lower total score. Ties favour higher qualifying points, then the earliest recorded attainment.</p><p>Other members appear only under masked FixIt IDs. Your own name is visible to you.</p></div>
  </>}
 </section>;
}
