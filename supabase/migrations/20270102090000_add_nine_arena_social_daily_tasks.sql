-- Add nine optional Arena/social Daily Civic Tasks without changing existing task history.
BEGIN;
ALTER TABLE private.fixit_daily_civic_task_completions DROP CONSTRAINT IF EXISTS fixit_daily_civic_task_completions_task_key_check;
ALTER TABLE private.fixit_daily_civic_task_completions ADD CONSTRAINT fixit_daily_civic_task_completions_task_key_check CHECK(task_key IN (
'referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz',
'join_fixit_arena','play_daily_challenge','challenge_a_friend','score_ten_daily','score_ten_friends','win_friends_challenge','follow_fixit_facebook','follow_fixit_x','finish_daily_under_8m'));
ALTER TABLE private.fixit_daily_task_proofs DROP CONSTRAINT IF EXISTS fixit_daily_task_proofs_task_key_check;
ALTER TABLE private.fixit_daily_task_proofs ADD CONSTRAINT fixit_daily_task_proofs_task_key_check CHECK(task_key IN (
'visit_about_page','open_explore','visit_complete_guide','watch_video_guide','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz','follow_fixit_facebook','follow_fixit_x'));
CREATE OR REPLACE FUNCTION private.fixit_get_daily_civic_task_set(p_local_date date)
RETURNS text[] LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_tasks text[]; v_anchor date; v_cycle_start date; v_order text[]; v_day_index integer;
BEGIN
 SELECT task_keys INTO v_tasks FROM private.fixit_daily_civic_task_sets WHERE local_date=p_local_date;
 IF FOUND THEN RETURN v_tasks; END IF;
 SELECT effective_from INTO v_anchor FROM private.fixit_daily_task_rotation_config WHERE singleton=true;
 IF v_anchor IS NULL OR p_local_date < v_anchor THEN
   -- Existing pre-cutover days retain the original 18-task selection pool.
   SELECT ARRAY(
     SELECT k FROM unnest(ARRAY['referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll']::text[]) k
     ORDER BY gen_random_uuid() LIMIT 3
   ) INTO v_tasks;
 ELSE
   v_cycle_start := v_anchor + (((p_local_date-v_anchor)/13)*13);
   INSERT INTO private.fixit_daily_task_rotation_cycles(cycle_start,task_order)
   SELECT v_cycle_start,ARRAY(
     SELECT task_key FROM unnest(ARRAY['referral_registration','support_or_challenge_report','share_report','share_poll','maintain_main_streak','maintain_power_streak','referred_user_locality_verification','visit_about_page','add_profile_image','enable_push_notifications','open_explore','enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified','update_gender','add_date_of_birth','vote_in_poll','open_impact_tracker','view_state_leaderboard','read_verified_report','read_report_status_history','filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question','read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz','join_fixit_arena','play_daily_challenge','challenge_a_friend','score_ten_daily','score_ten_friends','win_friends_challenge','follow_fixit_facebook','follow_fixit_x','finish_daily_under_8m']::text[]) task_key ORDER BY gen_random_uuid()
   ) ON CONFLICT(cycle_start) DO NOTHING;
   SELECT task_order INTO v_order FROM private.fixit_daily_task_rotation_cycles WHERE cycle_start=v_cycle_start;
   v_day_index := (p_local_date-v_cycle_start);
   v_tasks := ARRAY[v_order[v_day_index*3+1],v_order[v_day_index*3+2],v_order[v_day_index*3+3]];
 END IF;
 INSERT INTO private.fixit_daily_civic_task_sets(local_date,task_keys) VALUES(p_local_date,v_tasks)
 ON CONFLICT(local_date) DO NOTHING;
 SELECT task_keys INTO v_tasks FROM private.fixit_daily_civic_task_sets WHERE local_date=p_local_date;
 RETURN v_tasks;
END; $$;


-- Existing cycles may have the previous 30-task order.
-- Preserve already-materialised daily sets, but rebuild cycle orders for
-- dates that have not yet been materialised using the new 39-task pool.
UPDATE private.fixit_daily_task_rotation_cycles
SET task_order = ARRAY(
 SELECT task_key
 FROM unnest(ARRAY[
 'referral_registration','support_or_challenge_report','share_report','share_poll',
 'maintain_main_streak','maintain_power_streak','referred_user_locality_verification',
 'visit_about_page','add_profile_image','enable_push_notifications','open_explore',
 'enable_two_factor_auth','watch_video_guide','visit_complete_guide','get_locality_verified',
 'update_gender','add_date_of_birth','vote_in_poll','open_impact_tracker',
 'view_state_leaderboard','read_verified_report','read_report_status_history',
 'filter_explore_category','read_poll_scope','view_voted_poll_results','ask_fix_question',
 'read_privacy_policy','read_evidence_upload_guide','review_points_activity','civic_safety_quiz',
 'join_fixit_arena','play_daily_challenge','challenge_a_friend','score_ten_daily',
 'score_ten_friends','win_friends_challenge','follow_fixit_facebook','follow_fixit_x',
 'finish_daily_under_8m'
 ]::text[]) AS pool(task_key)
 ORDER BY gen_random_uuid()
)
WHERE cardinality(task_order) <> 39;

ALTER FUNCTION private.fixit_complete_daily_civic_task(uuid,text,uuid) RENAME TO fixit_complete_daily_civic_task_legacy;
CREATE OR REPLACE FUNCTION private.fixit_complete_daily_civic_task(p_user_id uuid,p_task_key text,p_source_id uuid DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE d date:=private.fixit_wat_date(); ok boolean:=false; ref text; ev jsonb:='{}'::jsonb; n integer; pts integer; ledger uuid;
BEGIN
 IF p_task_key NOT IN ('join_fixit_arena','play_daily_challenge','challenge_a_friend','score_ten_daily','score_ten_friends','win_friends_challenge','finish_daily_under_8m','follow_fixit_facebook','follow_fixit_x') THEN
  RETURN private.fixit_complete_daily_civic_task_legacy(p_user_id,p_task_key,p_source_id);
 END IF;
 IF p_user_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.fixit_feature_flags WHERE key='daily_civic_tasks_enabled' AND enabled) OR NOT(p_task_key=ANY(private.fixit_get_daily_civic_task_set(d))) THEN RETURN 0; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text||':'||d::text,0));
 IF EXISTS(SELECT 1 FROM private.fixit_daily_civic_task_completions WHERE user_id=p_user_id AND local_date=d AND task_key=p_task_key) THEN RETURN 0; END IF;
 CASE p_task_key
 WHEN 'join_fixit_arena' THEN SELECT user_id::text,jsonb_build_object('track',track) INTO ref,ev FROM public.arena_members WHERE user_id=p_user_id AND is_active; ok:=FOUND;
 WHEN 'play_daily_challenge' THEN SELECT session_id::text,jsonb_build_object('score',score) INTO ref,ev FROM public.arena_daily_attempts WHERE user_id=p_user_id AND day_key=d AND status='completed'; ok:=FOUND;
 WHEN 'score_ten_daily' THEN SELECT session_id::text,jsonb_build_object('score',score) INTO ref,ev FROM public.arena_daily_attempts WHERE user_id=p_user_id AND day_key=d AND status='completed' AND score>=10; ok:=FOUND;
 WHEN 'finish_daily_under_8m' THEN SELECT session_id::text,jsonb_build_object('elapsed_seconds',elapsed_seconds) INTO ref,ev FROM public.arena_daily_attempts WHERE user_id=p_user_id AND day_key=d AND status='completed' AND elapsed_seconds<480; ok:=FOUND;
 WHEN 'challenge_a_friend' THEN SELECT s.id::text,jsonb_build_object('session_id',s.id,'status',s.status) INTO ref,ev FROM public.arena_sessions s JOIN public.arena_session_participants p ON p.session_id=s.id WHERE s.session_type='friend' AND s.status IN('in_progress','completed') AND p.user_id=p_user_id AND (s.started_at AT TIME ZONE 'Africa/Lagos')::date=d ORDER BY s.started_at DESC LIMIT 1; ok:=FOUND;
 WHEN 'score_ten_friends' THEN SELECT p.session_id::text,jsonb_build_object('score',p.score) INTO ref,ev FROM public.arena_session_participants p JOIN public.arena_sessions s ON s.id=p.session_id WHERE p.user_id=p_user_id AND s.session_type='friend' AND s.status IN('in_progress','completed') AND p.score>=10 AND (s.started_at AT TIME ZONE 'Africa/Lagos')::date=d ORDER BY s.started_at DESC LIMIT 1; ok:=FOUND;
 WHEN 'follow_fixit_facebook' THEN SELECT proof_ref,jsonb_build_object('confirmed',true) INTO ref,ev FROM private.fixit_daily_task_proofs WHERE user_id=p_user_id AND local_date=d AND task_key=p_task_key
AND proof_ref=p_task_key AND verified_at IS NOT NULL
AND details->>'action'='confirmed'; ok:=FOUND;
 WHEN 'follow_fixit_x' THEN SELECT proof_ref,jsonb_build_object('confirmed',true) INTO ref,ev FROM private.fixit_daily_task_proofs WHERE user_id=p_user_id AND local_date=d AND task_key=p_task_key
AND proof_ref=p_task_key AND verified_at IS NOT NULL
AND details->>'action'='confirmed'; ok:=FOUND;
 WHEN 'win_friends_challenge' THEN SELECT p.session_id::text,jsonb_build_object('score',p.score,'opponent_score',o.score) INTO ref,ev FROM public.arena_session_participants p JOIN public.arena_sessions s ON s.id=p.session_id JOIN public.arena_session_participants o ON o.session_id=p.session_id AND o.user_id<>p.user_id WHERE p.user_id=p_user_id AND s.session_type='friend' AND s.status='completed' AND p.score>o.score AND (s.completed_at AT TIME ZONE 'Africa/Lagos')::date=d ORDER BY s.completed_at DESC LIMIT 1; ok:=FOUND;
 END CASE;
 IF NOT ok THEN RETURN 0; END IF;
 SELECT count(*) INTO n FROM private.fixit_daily_civic_task_completions WHERE user_id=p_user_id AND local_date=d;
 IF n>=3 THEN RETURN 0; END IF;
 pts:=CASE n WHEN 0 THEN 1 WHEN 1 THEN 2 ELSE 3 END;
 INSERT INTO public.community_points_ledger(user_id,points,event_type,idempotency_key,details) VALUES(p_user_id,pts,'daily_civic_task','daily-civic-task:'||p_user_id::text||':'||d::text||':'||p_task_key,jsonb_build_object('qualification','automatic','reason','daily_civic_task_completed','task_key',p_task_key,'local_date',d,'completion_number',n+1,'timezone','Africa/Lagos','evidence_ref',ref,'evidence',ev)) ON CONFLICT(idempotency_key) DO NOTHING RETURNING id INTO ledger;
 IF ledger IS NULL THEN RETURN 0; END IF;
 INSERT INTO private.fixit_daily_civic_task_completions(user_id,local_date,task_key,points_awarded,source_ref) VALUES(p_user_id,d,p_task_key,pts,ref) ON CONFLICT(user_id,local_date,task_key) DO NOTHING;
 RETURN pts;
END $$;

ALTER FUNCTION public.record_daily_civic_task_proof(text,text,jsonb) RENAME TO record_daily_civic_task_proof_legacy;
CREATE OR REPLACE FUNCTION public.record_daily_civic_task_proof(p_task_key text,p_proof_ref text DEFAULT '',p_details jsonb DEFAULT '{}'::jsonb)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); d date:=private.fixit_wat_date(); created timestamptz;
BEGIN
 IF p_task_key NOT IN('follow_fixit_facebook','follow_fixit_x') THEN RETURN public.record_daily_civic_task_proof_legacy(p_task_key,p_proof_ref,p_details); END IF;
 IF u IS NULL THEN RAISE EXCEPTION 'Sign in to complete this task.'; END IF;
 IF NOT(p_task_key=ANY(private.fixit_get_daily_civic_task_set(d))) THEN RAISE EXCEPTION 'This task is not assigned today.'; END IF;
 IF coalesce(p_details->>'confirmed','false')<>'true' OR coalesce((p_details->>'wait_seconds')::integer,0)<10 THEN RAISE EXCEPTION 'Open the official page and wait at least 10 seconds before confirming.'; END IF;
 INSERT INTO private.fixit_daily_task_proofs(user_id,local_date,task_key,proof_ref,details) VALUES(u,d,p_task_key,p_task_key,jsonb_build_object('confirmed',true,'wait_seconds',10)) ON CONFLICT(user_id,local_date,task_key,proof_ref) DO UPDATE SET details=excluded.details;
 SELECT completed_at INTO created FROM private.fixit_daily_task_proofs WHERE user_id=u AND local_date=d AND task_key=p_task_key AND proof_ref=p_task_key;
 IF created IS NULL OR now()-created<interval '10 seconds' THEN RETURN 0; END IF;
 RETURN private.fixit_complete_daily_civic_task(u,p_task_key,NULL);
END $$;

CREATE OR REPLACE FUNCTION private.fixit_daily_arena_task_sync()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid; sid uuid;
BEGIN
 IF TG_TABLE_NAME='arena_members' THEN
  u:=coalesce(NEW.user_id,OLD.user_id); PERFORM private.fixit_complete_daily_civic_task(u,'join_fixit_arena',NULL);
 ELSIF TG_TABLE_NAME='arena_daily_attempts' THEN
  u:=coalesce(NEW.user_id,OLD.user_id); PERFORM private.fixit_complete_daily_civic_task(u,'play_daily_challenge',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'score_ten_daily',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'finish_daily_under_8m',NULL);
 ELSIF TG_TABLE_NAME='arena_sessions' THEN
  sid:=coalesce(NEW.id,OLD.id); FOR u IN SELECT user_id FROM public.arena_session_participants WHERE session_id=sid LOOP
   PERFORM private.fixit_complete_daily_civic_task(u,'challenge_a_friend',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'score_ten_friends',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'win_friends_challenge',NULL);
  END LOOP;
 ELSE
  u:=coalesce(NEW.user_id,OLD.user_id); PERFORM private.fixit_complete_daily_civic_task(u,'challenge_a_friend',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'score_ten_friends',NULL); PERFORM private.fixit_complete_daily_civic_task(u,'win_friends_challenge',NULL);
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS fixit_daily_arena_member_task_sync ON public.arena_members;
CREATE TRIGGER fixit_daily_arena_member_task_sync AFTER INSERT OR UPDATE OF is_active ON public.arena_members FOR EACH ROW EXECUTE FUNCTION private.fixit_daily_arena_task_sync();
DROP TRIGGER IF EXISTS fixit_daily_arena_attempt_task_sync ON public.arena_daily_attempts;
CREATE TRIGGER fixit_daily_arena_attempt_task_sync AFTER INSERT OR UPDATE OF status,score,elapsed_seconds ON public.arena_daily_attempts FOR EACH ROW EXECUTE FUNCTION private.fixit_daily_arena_task_sync();
DROP TRIGGER IF EXISTS fixit_daily_arena_session_task_sync ON public.arena_sessions;
CREATE TRIGGER fixit_daily_arena_session_task_sync AFTER INSERT OR UPDATE OF status,started_at,completed_at ON public.arena_sessions FOR EACH ROW EXECUTE FUNCTION private.fixit_daily_arena_task_sync();
DROP TRIGGER IF EXISTS fixit_daily_arena_participant_task_sync ON public.arena_session_participants;
CREATE TRIGGER fixit_daily_arena_participant_task_sync AFTER INSERT OR UPDATE OF score ON public.arena_session_participants FOR EACH ROW EXECUTE FUNCTION private.fixit_daily_arena_task_sync();
COMMIT;
