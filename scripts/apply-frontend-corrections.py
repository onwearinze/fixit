from pathlib import Path

path = Path('src/components/FixItArena.tsx')
s = path.read_text(encoding='utf-8')

# useRef is used to make the initial recovery idempotent within a mounted component.
old = "import {useCallback,useEffect,useMemo,useState} from 'react';"
new = "import {useCallback,useEffect,useMemo,useRef,useState} from 'react';"
assert s.count(old) == 1, 'Expected React hooks import was not found exactly once.'
s = s.replace(old, new)

# Add remaining-time support without resetting an already-running server timer.
old = "const loadQuestion=useCallback(async(s:Session,ids:string[],index:number)=>{if(!supabase)return;const id=ids[index];if(!id){setQuestion(null);return}const {error:presentError}=await supabase.rpc('arena_present_question',{p_session_id:s.id,p_question_id:id});if(presentError){flash(presentError.message);return}const {data,error}=await supabase.from('arena_questions').select('id,category,subcategory,question_text,options,difficulty').eq('id',id).single();if(error){flash(error.message);return}setQuestion(data as Question);setAnswer(null);setSeconds(50)},[flash]);"
new = "const loadQuestion=useCallback(async(s:Session,ids:string[],index:number,remainingSeconds=50)=>{if(!supabase)return;const id=ids[index];if(!id){setQuestion(null);return}const {error:presentError}=await supabase.rpc('arena_present_question',{p_session_id:s.id,p_question_id:id});if(presentError){flash(presentError.message);return}const {data,error}=await supabase.from('arena_questions').select('id,category,subcategory,question_text,options,difficulty').eq('id',id).single();if(error){flash(error.message);return}setQuestion(data as Question);setAnswer(null);setSeconds(Math.max(1,Math.min(50,remainingSeconds)))},[flash]);"
assert s.count(old) == 1, 'Expected loadQuestion function was not found exactly once.'
s = s.replace(old, new)

# Recover a session and synchronise missed attempts after membership has loaded.
anchor = " useEffect(()=>{void loadMembership()},[loadMembership]);\n useEffect(()=>{void loadBoard()},[loadBoard]);"
insert = """ useEffect(()=>{void loadMembership()},[loadMembership]);
 const recoveryStarted=useRef(false);
 useEffect(()=>{
  if(!supabase||!userId||!joined||recoveryStarted.current)return;
  recoveryStarted.current=true;
  let live=true;
  void (async()=>{
   const {error:missError}=await supabase!.rpc('arena_sync_daily_miss');
   if(missError&&live)flash(missError.message);
   const {data,error}=await supabase!.rpc('arena_resume_active_session');
   if(!live)return;
   if(error){flash(error.message);return}
   if(!data?.found)return;
   const {data:row,error:rowError}=await supabase!.from('arena_sessions')
    .select('id,owner_id,session_type,status,track,question_count,question_ids,started_at,invite_code')
    .eq('id',data.session_id).maybeSingle();
   if(!live)return;
   if(rowError||!row){if(rowError)flash(rowError.message);return}
   const restored:Session={id:row.id,status:row.status,track:row.track as Track,
    question_count:row.question_count,current_index:Number(data.current_index||0),
    started_at:row.started_at,invite_code:row.invite_code};
   setMode(row.session_type==='friend'?'friends':'daily');
   setSession(restored);
   setQuestionIds(Array.isArray(row.question_ids)?row.question_ids:[]);
   setIsInviteOwner(row.owner_id===userId);
   if(row.invite_code){setInviteCode(row.invite_code);const url=new URL(window.location.href);url.searchParams.set('arena_invite',row.invite_code);url.hash='arena';setInviteUrl(url.toString())}
   if(data.result_only){setResult({score:Number(data.score||0),total:Number(data.question_count||row.question_count),status:data.status==='forfeited'?'forfeited':'completed'});setSession(null);setQuestion(null);return}
   if(data.status==='waiting'){setQuestion(null);return}
   if(data.status==='in_progress'&&data.question_id){
    await loadQuestion(restored,row.question_ids,Number(data.current_index||0),Number(data.remaining_seconds||50));
   }
  })();
  return()=>{live=false};
 },[joined,userId,loadQuestion,flash]);
 useEffect(()=>{void loadBoard()},[loadBoard]);"""
assert s.count(anchor) == 1, 'Expected membership/leaderboard effects anchor was not found exactly once.'
s = s.replace(anchor, insert)

# Do not let a user re-enter the ready state if the server already started the match.
path.write_text(s, encoding='utf-8')
print('Applied frontend recovery changes to', path)
