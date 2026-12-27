import {useCallback,useEffect,useState} from 'react';
import {Award,Medal,RefreshCw,Trophy} from 'lucide-react';
import {supabase} from '../lib/supabase';

type Scope='national'|'state';
type Entry={position:number;label:string;is_me:boolean;qualifying_points:number;best_main_streak:number;best_power_streak:number;power_activity_days:number;combined_score:number};
type Board={scope:Scope;scope_key:string;leaderboard_date:string|null;top:Entry[];me:Entry|null};
const number=(n:number)=>Number(n||0).toLocaleString('en-NG');
const dateLabel=(value:string|null)=>value?new Date(`${value}T12:00:00+01:00`).toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric'}):'Awaiting first snapshot';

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
 return <section className="leaderboard-page">
  <div className="leaderboard-intro"><div className="leaderboard-emblem"><Trophy size={30}/></div><div><span className="eyebrow">FIXIT COMMUNITY HONOURS</span><h2>Leaderboards</h2><p>Recognising consistent civic participation across Nigeria.</p></div></div>
  {!verified?<div className="leaderboard-empty"><Award size={28}/><h3>Verify your locality to join</h3><p>Leaderboards are limited to locality-verified members. Complete verification from My profile to participate.</p></div>:<>
   <div className="leaderboard-switch" role="tablist" aria-label="Leaderboard scope"><button role="tab" aria-selected={scope==='national'} className={scope==='national'?'active':''} onClick={()=>setScope('national')}>National</button><button role="tab" aria-selected={scope==='state'} className={scope==='state'?'active':''} onClick={()=>setScope('state')}>{state||'My state'}</button><button className="leaderboard-refresh" onClick={()=>void load()} disabled={busy} aria-label="Refresh leaderboard"><RefreshCw size={16}/></button></div>
   <div className="leaderboard-meta"><span>{board?.scope_key|| (scope==='national'?'Nigeria':state)} leaderboard</span><span>Daily snapshot · {dateLabel(board?.leaderboard_date||null)}</span></div>
   {busy?<div className="leaderboard-empty">Loading verified rankings…</div>:error?<div className="leaderboard-empty"><p>{error}</p><button className="btn btn-outline btn-small" onClick={()=>void load()}>Try again</button></div>:<>
    {rows.length>=3&&<div className="leaderboard-podium" aria-label="Top three"><div className="podium-place second"><span className="podium-medal"><Medal size={22}/></span><b>{rows[1]?.label}</b><strong>2</strong><small>{number(rows[1]?.qualifying_points||0)} points</small></div><div className="podium-place first"><span className="podium-medal"><Trophy size={25}/></span><b>{rows[0]?.label}</b><strong>1</strong><small>{number(rows[0]?.qualifying_points||0)} points</small></div><div className="podium-place third"><span className="podium-medal"><Medal size={20}/></span><b>{rows[2]?.label}</b><strong>3</strong><small>{number(rows[2]?.qualifying_points||0)} points</small></div></div>}
    <div className="leaderboard-table-wrap"><div className="leaderboard-table-heading"><div><h3>Top 100</h3><p>Four equally weighted rankings · lower combined score wins</p></div><span>{rows.length} members</span></div><div className="leaderboard-table-scroll"><table className="leaderboard-table"><thead><tr><th>Rank</th><th>Member</th><th>Points</th><th>Main best</th><th>Power best</th><th>Power days</th><th>Score</th></tr></thead><tbody>{rows.map(row=><tr key={row.position} className={`${row.is_me?'is-me':''} ${row.position<=3?'top-three':''}`}><td><b className="leaderboard-rank">{row.position}</b></td><td><span className="leaderboard-member">{row.label}{row.is_me&&<small>You</small>}</span></td><td>{number(row.qualifying_points)}</td><td>{number(row.best_main_streak)}d</td><td>{number(row.best_power_streak)}d</td><td>{number(row.power_activity_days)}</td><td><b>{number(row.combined_score)}</b></td></tr>)}</tbody></table></div></div>
    {board?.me&&board.me.position>100&&<div className="leaderboard-my-position"><div><span className="eyebrow">YOUR CURRENT POSITION</span><b>#{number(board.me.position)} · {board.me.label}</b><small>Your position is shown separately because it is outside the top 100.</small></div><strong>{number(board.me.combined_score)}<small>combined score</small></strong></div>}
    {!rows.length&&<div className="leaderboard-empty"><Trophy size={28}/><h3>No rankings yet</h3><p>The first daily snapshot will appear after the scheduled leaderboard run.</p></div>}
   </>}
   <div className="leaderboard-rules"><b>How ranking works</b><p>Each member receives a position in qualifying points, best Main Streak, best Power Streak and distinct Power-activity days. These four positions are added together. The lowest total ranks highest. Ties favour higher qualifying points, then the earliest recorded attainment.</p><p>Other members appear only under masked FixIt IDs. Your own name is visible to you.</p></div>
  </>}
 </section>;
}
