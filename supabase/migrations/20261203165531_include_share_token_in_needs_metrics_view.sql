-- Exact source recovered from the live Supabase migration ledger.
-- Source-history recovery only: this migration is already applied in production.
CREATE OR REPLACE VIEW public.needs_with_metrics AS
 SELECT n.id,n.reporter_id,n.title,n.description,n.category,n.state,n.lga,n.community,n.people_affected,n.urgency,n.suggested_solution,n.evidence,n.status,n.verification_score,n.urgency_score,n.duration_score,n.affected_score,n.verified_at,n.verified_by,n.resolution_note,n.created_at,n.updated_at,
 count(v.id) FILTER (WHERE v.vote='support'::public.vote_type)::integer AS support_count,
 count(v.id) FILTER (WHERE v.vote='challenge'::public.vote_type)::integer AS challenge_count,
 round(LEAST(100::bigint,count(v.id) FILTER (WHERE v.vote='support'::public.vote_type))::numeric*0.25+n.verification_score::numeric*0.25+n.urgency_score::numeric*0.25+n.affected_score::numeric*0.15+LEAST(100::numeric,floor(EXTRACT(epoch FROM now()-n.created_at)/86400::numeric/30::numeric*10::numeric))*0.10)::integer AS priority_score,n.share_token
 FROM public.needs n LEFT JOIN public.need_votes v ON v.need_id=n.id GROUP BY n.id;
