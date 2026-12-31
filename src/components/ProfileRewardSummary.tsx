import {useEffect,useState} from 'react';
import {Award,Flame,Users,Zap,Gamepad2} from 'lucide-react';
import {supabase} from '../lib/supabase';

type Summary={earned_points?:number;transferred_points?:number;points_balance?:number;arena_points_earned?:number;qualifying_points?:number};
type Streak={current_streak?:number};
type Referrals={total_referred?:number};
export function ProfileRewardSummary(){
 const [points,setPoints]=useState<number|null>(null),[arena,setArena]=useState<number|null>(null),[main,setMain]=useState<number|null>(null),[power,setPower]=useState<number|null>(null),[referrals,setReferrals]=useState<number|null>(null);
 useEffect(()=>{let active=true;async function load(){if(!supabase)return;const [p,s,r]=await Promise.all([supabase.rpc('get_my_reward_summary'),supabase.rpc('get_my_reward_progress'),supabase.rpc('get_my_referral_summary')]);if(!active)return;const ps=(Array.isArray(p.data)?p.data[0]:p.data) as Summary|null;const rs=(Array.isArray(r.data)?r.data[0]:r.data) as Referrals|null;const streak=s.data as any;setPoints(ps?Number(ps.points_balance??(Number(ps.earned_points||0)+Number(ps.transferred_points||0))):0);setArena(ps?Number(ps.arena_points_earned||0):0);setMain(Number((streak?.main_streak as Streak|undefined)?.current_streak||0));setPower(Number((streak?.power_streak as Streak|undefined)?.current_streak||0));setReferrals(Number(rs?.total_referred||0))}void load();return()=>{active=false}},[]);
 const fmt=(n:number|null)=>n===null?'…':n.toLocaleString('en-NG',{minimumFractionDigits:2,maximumFractionDigits:2});
 const values=[{label:'Points balance',value:points,icon:Award,tone:'gold',decimal:true},{label:'Arena-earned points',value:arena,icon:Gamepad2,tone:'green',decimal:true},{label:'Main Streak',value:main,icon:Flame,tone:'orange',decimal:false},{label:'Power Streak',value:power,icon:Zap,tone:'purple',decimal:false},{label:'Referrals',value:referrals,icon:Users,tone:'green',decimal:false}];
 return <div className="profile-reward-summary">{values.map(item=><div className={`profile-summary-stat ${item.tone}`} key={item.label}><item.icon size={19}/><b>{item.value===null?'…':item.decimal?fmt(item.value):item.value.toLocaleString('en-NG')}</b><span>{item.label}</span></div>)}</div>;
}
