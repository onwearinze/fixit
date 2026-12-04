CREATE TABLE IF NOT EXISTS public.need_vote_metrics(
 need_id uuid PRIMARY KEY REFERENCES public.needs(id) ON DELETE CASCADE,
 support_count integer NOT NULL DEFAULT 0 CHECK(support_count>=0),
 challenge_count integer NOT NULL DEFAULT 0 CHECK(challenge_count>=0),
 updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.need_vote_metrics(need_id,support_count,challenge_count)
SELECT n.id,count(v.id) FILTER(WHERE v.vote='support')::integer,count(v.id) FILTER(WHERE v.vote='challenge')::integer
FROM public.needs n LEFT JOIN public.need_votes v ON v.need_id=n.id GROUP BY n.id
ON CONFLICT(need_id) DO UPDATE SET support_count=EXCLUDED.support_count,challenge_count=EXCLUDED.challenge_count,updated_at=now();
ALTER TABLE public.need_vote_metrics ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS public_read_need_vote_metrics ON public.need_vote_metrics;
CREATE POLICY public_read_need_vote_metrics ON public.need_vote_metrics FOR SELECT TO anon,authenticated USING(true);
REVOKE ALL ON public.need_vote_metrics FROM anon,authenticated;
GRANT SELECT ON public.need_vote_metrics TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.sync_need_vote_metrics()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 IF TG_OP='INSERT' THEN
  INSERT INTO public.need_vote_metrics(need_id,support_count,challenge_count)
  VALUES(NEW.need_id,CASE WHEN NEW.vote='support' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='challenge' THEN 1 ELSE 0 END)
  ON CONFLICT(need_id) DO UPDATE SET support_count=public.need_vote_metrics.support_count+EXCLUDED.support_count,challenge_count=public.need_vote_metrics.challenge_count+EXCLUDED.challenge_count,updated_at=now();
  RETURN NEW;
 ELSIF TG_OP='DELETE' THEN
  UPDATE public.need_vote_metrics SET support_count=GREATEST(0,support_count-CASE WHEN OLD.vote='support' THEN 1 ELSE 0 END),challenge_count=GREATEST(0,challenge_count-CASE WHEN OLD.vote='challenge' THEN 1 ELSE 0 END),updated_at=now() WHERE need_id=OLD.need_id;
  RETURN OLD;
 ELSE
  UPDATE public.need_vote_metrics SET support_count=GREATEST(0,support_count-CASE WHEN OLD.vote='support' THEN 1 ELSE 0 END),challenge_count=GREATEST(0,challenge_count-CASE WHEN OLD.vote='challenge' THEN 1 ELSE 0 END),updated_at=now() WHERE need_id=OLD.need_id;
  INSERT INTO public.need_vote_metrics(need_id,support_count,challenge_count)
  VALUES(NEW.need_id,CASE WHEN NEW.vote='support' THEN 1 ELSE 0 END,CASE WHEN NEW.vote='challenge' THEN 1 ELSE 0 END)
  ON CONFLICT(need_id) DO UPDATE SET support_count=public.need_vote_metrics.support_count+EXCLUDED.support_count,challenge_count=public.need_vote_metrics.challenge_count+EXCLUDED.challenge_count,updated_at=now();
  RETURN NEW;
 END IF;
END;$fn$;
REVOKE ALL ON FUNCTION public.sync_need_vote_metrics() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS sync_need_vote_metrics_after_vote ON public.need_votes;
CREATE TRIGGER sync_need_vote_metrics_after_vote AFTER INSERT OR UPDATE OR DELETE ON public.need_votes FOR EACH ROW EXECUTE FUNCTION public.sync_need_vote_metrics();
CREATE OR REPLACE VIEW public.needs_with_metrics WITH (security_invoker=true) AS
SELECT n.id,n.reporter_id,n.title,n.description,n.category,n.state,n.lga,n.community,n.people_affected,n.urgency,n.suggested_solution,n.evidence,n.status,n.verification_score,n.urgency_score,n.duration_score,n.affected_score,n.verified_at,n.verified_by,n.resolution_note,n.created_at,n.updated_at,
 COALESCE(m.support_count,0)::integer AS support_count,COALESCE(m.challenge_count,0)::integer AS challenge_count,
 round(LEAST(100::bigint,COALESCE(m.support_count,0)::bigint)::numeric*0.25+n.verification_score::numeric*0.25+n.urgency_score::numeric*0.25+n.affected_score::numeric*0.15+LEAST(100::numeric,floor(EXTRACT(epoch FROM now()-n.created_at)/86400::numeric/30::numeric*10::numeric))*0.10)::integer AS priority_score,
 n.share_token
FROM public.needs n LEFT JOIN public.need_vote_metrics m ON m.need_id=n.id;
GRANT SELECT ON public.needs_with_metrics TO anon,authenticated;
